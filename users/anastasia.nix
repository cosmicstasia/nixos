# Public identity data shared by all hosts (no private keys or secrets).
{
  name = "anastasia";
  fullName = "Anastasia Coffman";
  email = "anastasiacoffman7@gmail.com";

  signerKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII7NtXra0OpPLfysYZhtvKbTrS6mUnJya1vnI5LXl7yl"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJMyohazDDiCMZxIfTuHIU4m6FQDDt4DHO86Wc1QenvX anastasia@omarchy"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDK1v4ijN1zWAgPFFAyPXVDTGjtw3ra2dRLTFGrnHKkX anastasia@macbook"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICe+R0SCMgQ6OJb6I7nhT0QspmZqsSqj1l059xPf6QLO anastasia@dell-xps"
  ];

  sshAuthorizedKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJMyohazDDiCMZxIfTuHIU4m6FQDDt4DHO86Wc1QenvX anastasia@omarchy"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICe+R0SCMgQ6OJb6I7nhT0QspmZqsSqj1l059xPf6QLO anastasia@dell-xps"
  ];
}
