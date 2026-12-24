# Agent Runbook: Deploy Attic to Kubernetes

**Goal:** deploy Attic (`atticd`) on the existing Kubernetes cluster as a Nix binary cache named `nix-cache`, backed by the existing RustFS/S3 service at `https://s3.brookmimir.com`, and expose it publicly for anonymous reads at `https://attic.brookmimir.com/`.

**Success criteria:**

- `kubectl -n attic rollout status deploy/atticd` succeeds.
- `atticd` stores its data in a private S3 bucket named `nix-attic` on `https://s3.brookmimir.com`, using the **existing S3 credentials** the user already has for Restic/s3.brookmimir.com.
- `https://attic.brookmimir.com/nix-cache/nix-cache-info` responds `200` **without any token**.
- Pushing a test path with an Attic push token works.
- The S3 bucket itself is **not** public; only Attic's public cache endpoint is readable anonymously.
- No credential or token value is printed in your reply, written into a repository file, or left in a temporary file.

## Rules

1. **Never print secrets.** Do not `cat` env files, Secret values, tokens, or credentials into chat/logs. Verify only key names (e.g. `cut -d= -f1 file`).
2. **Use the existing S3 credentials.** Find the credentials already configured for Restic (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`). If they are only available from the NixOS host's sops secret, ask the user to provide a root-only env file on the server. Do not generate new RustFS keys unless the user asks.
3. **Never make the S3 bucket public.** Do not add anonymous bucket policies; Attic serves public Nix reads itself.
4. **Preserve existing cluster resources.** Inspect before creating/changing ingress classes, issuers, DNS, or storage classes. Do not modify other apps or the existing `s3.brookmimir.com` proxy.
5. **Ask/report instead of guessing** if DNS for `attic.brookmimir.com` cannot be pointed at the cluster, or if no ingress/TLS/StorageClass exists.

## Step 1 — Inspect the cluster

```sh
kubectl config current-context
kubectl get nodes -o wide
kubectl get ingressclass
kubectl get storageclass
kubectl get clusterissuer,issuer -A
kubectl get ingress -A
kubectl get svc -A
```

Note the ingress controller class, cert-manager issuer (if any), default StorageClass, and the existing external hostname pattern. If cert-manager or an ingress controller is missing, report that and do not expose plain HTTP publicly.

## Step 2 — Create the private bucket

Create a private bucket named `nix-attic` on `https://s3.brookmimir.com` using the existing S3 credentials. For example from a machine with the AWS CLI:

```sh
export AWS_ACCESS_KEY_ID=...       # existing credentials
export AWS_SECRET_ACCESS_KEY=...
export AWS_DEFAULT_REGION=us-east-1
aws --endpoint-url https://s3.brookmimir.com s3api create-bucket --bucket nix-attic
aws --endpoint-url https://s3.brookmimir.com s3api head-bucket --bucket nix-attic
```

Do not attach a public bucket policy. If RustFS already has the bucket, reuse it.

Verify it is private:

```sh
curl -i https://s3.brookmimir.com/nix-attic/   # expect 403
```

## Step 3 — Namespace and Kubernetes Secret

```sh
kubectl create namespace attic
```

Prepare a root-only temporary env file with:

```dotenv
ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=<output of: openssl genrsa -traditional 4096 | base64 -w0>
AWS_ACCESS_KEY_ID=<existing S3 access key>
AWS_SECRET_ACCESS_KEY=<existing S3 secret key>
AWS_DEFAULT_REGION=us-east-1
```

Then create the Secret without echoing values:

```sh
umask 077
kubectl -n attic create secret generic attic-env \
  --from-env-file=/path/to/attic.env \
  --dry-run=client -o yaml | kubectl apply -f -
shred -u /path/to/attic.env
```

Verify the key names only:

```sh
kubectl -n attic get secret attic-env -o go-template='{{range $k,$v := .data}}{{$k}}{{"\n"}}{{end}}'
```

## Step 4 — Storage, ConfigMap, Deployment, Service

Create a 1 GiB RWO PVC using the cluster's default StorageClass (add `storageClassName` if there is no default):

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: attic-data
  namespace: attic
spec:
  accessModes: ["ReadWriteOnce"]
  resources:
    requests:
      storage: 1Gi
```

Apply the ConfigMap. Adjust nothing except the hostname if the user approved a different one; `api-endpoint` must end with `/`.

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: attic-config
  namespace: attic
data:
  server.toml: |
    listen = "[::]:8080"
    allowed-hosts = ["attic.brookmimir.com"]
    api-endpoint = "https://attic.brookmimir.com/"

    [database]
    url = "sqlite:///data/server.db?mode=rwc"

    [storage]
    type = "s3"
    bucket = "nix-attic"
    region = "us-east-1"
    endpoint = "https://s3.brookmimir.com"

    [chunking]
    nar-size-threshold = 1048576
    min-size = 262144
    avg-size = 1048576
    max-size = 4194304

    [compression]
    type = "zstd"
```

Apply the Deployment and Service. Use `Recreate` so two pods never share the SQLite database. Use TCP probes because `allowed-hosts` rejects probe requests that use the pod IP as `Host`.

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: atticd
  namespace: attic
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: atticd
  template:
    metadata:
      labels:
        app: atticd
    spec:
      securityContext:
        fsGroup: 0
      containers:
        - name: atticd
          image: ghcr.io/zhaofengli/attic:latest
          imagePullPolicy: IfNotPresent
          args: ["-f", "/etc/attic/server.toml"]
          envFrom:
            - secretRef:
                name: attic-env
          ports:
            - name: http
              containerPort: 8080
          readinessProbe:
            tcpSocket:
              port: http
            initialDelaySeconds: 2
            periodSeconds: 5
          livenessProbe:
            tcpSocket:
              port: http
            initialDelaySeconds: 10
            periodSeconds: 20
          resources:
            requests:
              cpu: 50m
              memory: 128Mi
            limits:
              cpu: "1"
              memory: 1Gi
          volumeMounts:
            - name: config
              mountPath: /etc/attic
              readOnly: true
            - name: data
              mountPath: /data
      volumes:
        - name: config
          configMap:
            name: attic-config
        - name: data
          persistentVolumeClaim:
            claimName: attic-data
---
apiVersion: v1
kind: Service
metadata:
  name: atticd
  namespace: attic
spec:
  selector:
    app: atticd
  ports:
    - name: http
      port: 80
      targetPort: http
```

Wait for rollout and check logs (logs must not contain secret values):

```sh
kubectl -n attic rollout status deploy/atticd
kubectl -n attic logs deploy/atticd --tail=50
```

## Step 5 — Ingress and TLS

Create an Ingress for `attic.brookmimir.com` using the ingress class and TLS/issuer discovered in Step 1. Example for ingress-nginx + cert-manager:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: attic
  namespace: attic
  annotations:
    cert-manager.io/cluster-issuer: <DISCOVERED_ISSUER>
    # Large pushes upload many chunks; ingress-nginx's default 60 s read
    # timeout returns 504 midway through big paths (e.g. Strata).
    nginx.ingress.kubernetes.io/proxy-read-timeout: "600"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "600"
    nginx.ingress.kubernetes.io/proxy-body-size: "0"
spec:
  ingressClassName: <DISCOVERED_INGRESS_CLASS>
  tls:
    - hosts: ["attic.brookmimir.com"]
      secretName: attic-tls
  rules:
    - host: attic.brookmimir.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: atticd
                port:
                  name: http
```

Verify DNS resolves `attic.brookmimir.com` to the cluster ingress address. If it does not and you cannot update DNS, stop and report the required DNS record. Wait for the TLS certificate, then:

```sh
curl -fsS -H 'Host: attic.brookmimir.com' http://127.0.0.1:8080/  # optional port-forward
curl -i https://attic.brookmimir.com/                             # expect an Attic response, not auth
```

## Step 6 — Create the cache and tokens

The `attic` CLI is needed to create/configure a cache. Run it on any Nix-capable machine that can reach `https://attic.brookmimir.com/` (or use the temporary pod recipe below).

1. Create an admin token using `atticadm` in the running pod:

```sh
ADMIN_TOKEN="$(kubectl -n attic exec deploy/atticd -- \
  atticadm -f /etc/attic/server.toml make-token \
  --sub anastasia --validity '1y' --pull '*' --push '*' \
  --create-cache '*' --configure-cache '*' \
  --configure-cache-retention '*' --delete '*')"
```

Do not echo or save `ADMIN_TOKEN` in plaintext/chat. Use it only for the next commands.

2. Using `attic` (from `attic-client`) on a Nix machine:

```sh
nix shell nixpkgs#attic-client -c attic login attic https://attic.brookmimir.com/ "$ADMIN_TOKEN"
nix shell nixpkgs#attic-client -c attic cache create attic:nix-cache --public
nix shell nixpkgs#attic-client -c attic cache info attic:nix-cache
unset ADMIN_TOKEN
```

`cache info` prints the public key (`nix-cache:...`). Record it for the final report.

3. Make a push token for the laptops and store it in a Kubernetes Secret, not in chat:

```sh
PUSH_TOKEN="$(kubectl -n attic exec deploy/atticd -- \
  atticadm -f /etc/attic/server.toml make-token \
  --sub anastasia --validity '1y' --pull nix-cache --push nix-cache)"
kubectl -n attic create secret generic attic-push-token \
  --from-literal=token="$PUSH_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -
unset PUSH_TOKEN
```

The user can retrieve it with:

```sh
kubectl -n attic get secret attic-push-token -o jsonpath='{.data.token}' | base64 -d
```

### If the agent has no Nix-capable machine

Run a temporary pod on the cluster with `nixos/nix` and use the `attic` CLI there:

```sh
kubectl -n attic run attic-cli --image=nixos/nix:latest --restart=Never --command -- sleep infinity
kubectl -n attic exec attic-cli -- nix --extra-experimental-features 'nix-command flakes' profile add nixpkgs#attic-client
```

Then `kubectl -n attic exec -it attic-cli -- attic login ...` and run the cache commands; delete the pod (`kubectl -n attic delete pod attic-cli`) afterwards. If the cluster cannot pull `nixos/nix` or reach `cache.nixos.org`, report that instead of modifying the server.

## Step 7 — Verify public reads and private bucket

```sh
# Must be 200 with no Authorization header and no token:
curl -fsS https://attic.brookmimir.com/nix-cache/nix-cache-info

# Must be 403/404 (bucket stays private):
curl -i https://s3.brookmimir.com/nix-attic/

# From a machine with the push token configured:
# attic push attic:nix-cache /nix/store/...-some-built-package
```

If the user has a Nix store path available to test, push a small path and verify `curl -fsS https://attic.brookmimir.com/nix-cache/<hash>.narinfo` works without credentials. Otherwise report that the cache is public and ready for the client test.

## Step 8 — Final report (no secrets)

Return:

- Ingress URL and cache endpoint: `https://attic.brookmimir.com/nix-cache`
- Public key from `attic cache info` (safe to share: `nix-cache:...`)
- Namespace and resources created (`attic` namespace: PVC, ConfigMap, Secret names, Deployment, Service, Ingress)
- Push-token retrieval command (not the token)
- Whether DNS/TLS was automatic or needs a manual record
- Whether S3 bucket was created or already existed; confirm it is private
- Client-side Nix settings the user needs:

```nix
nix.settings = {
  substituters = lib.mkForce [
    "https://attic.brookmimir.com/nix-cache"
    "https://cache.nixos.org"
    "https://nix-community.cachix.org"
  ];
  trusted-public-keys = lib.mkForce [
    "nix-cache:<PUBLIC_KEY>"
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
  ];
  connect-timeout = 5;
};
```

## Rollback

If deployment fails after creating resources, remove the namespace:

```sh
kubectl delete namespace attic
```

Do **not** delete the `nix-attic` S3 bucket unless the user explicitly asks. The cache can be rebuilt; the bucket is separate from Restic backups.
