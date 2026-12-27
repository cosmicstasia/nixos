# Hyprland tiling compositor configuration and key bindings (Lua config).
{ config, lib, pkgs, ... }:
let
  ghostty = "${pkgs.ghostty}/bin/ghostty";
  fileManager = lib.getExe pkgs.strata;
  btop = "${pkgs.btop}/bin/btop";
  qs = "${pkgs.quickshell}/bin/qs";
  lockScreen = "${pkgs.callPackage ../../pkgs/lock-screen.nix { }}/bin/lock-screen";
  omasnap = pkgs.callPackage ../../pkgs/omasnap.nix { };
  screenshot = "${pkgs.callPackage ../../pkgs/screenshot.nix { inherit omasnap; }}/bin/screenshot";
  screenrec = "${pkgs.callPackage ../../pkgs/screenrec.nix { }}/bin/screenrec";
  reminder = "${pkgs.callPackage ../../pkgs/reminder.nix { }}/bin/reminder";
  windowMinimize = "${pkgs.callPackage ../../pkgs/window-minimize.nix { }}/bin/dotfiles-window-minimize";
  webapp = "${pkgs.callPackage ../../pkgs/webapp.nix { }}/bin/webapp";
  podman-tui = "${pkgs.podman-tui}/bin/podman-tui";
  nmtui = "${pkgs.networkmanager}/bin/nmtui";
  bluetui = "${pkgs.bluetui}/bin/bluetui";
  wpctl = "${pkgs.wireplumber}/bin/wpctl";
  brightnessctl = "${pkgs.brightnessctl}/bin/brightnessctl";
  playerctl = "${pkgs.playerctl}/bin/playerctl";
in
{
  wayland.systemd.target = "hyprland-session.target";

  wayland.windowManager.hyprland = {
    enable = true;
    configType = "lua";
    package = null;
    portalPackage = null;
    systemd.enable = true;
    plugins = [
      pkgs.hyprlandPlugins.hyprspace
      pkgs.hyprlandPlugins.hyprbars
    ];

    extraConfig = ''
      local theme = dofile((os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/theme.lua")

      local function with_alpha(rgb, alpha_hex)
        local hex = rgb:match("^rgb%((%x%x%x%x%x%x)%)$")
        return hex and ("rgba(" .. hex .. alpha_hex .. ")") or rgb
      end

      -- Plugins are declared just above this block; on the first config pass
      -- they may not be loaded yet and Hyprland restarts the parse.
      local hyprspace_loaded = false
      local hyprbars_loaded = false
      for _, plugin in ipairs(hl.get_loaded_plugins()) do
        if plugin.name == "Hyprspace" then
          hyprspace_loaded = true
        elseif plugin.name == "hyprbars" then
          hyprbars_loaded = true
        end
      end

      hl.monitor({
        output = "",
        mode = "preferred",
        position = "auto",
        scale = 1,
      })

      -- Persisted per-monitor choices written by monitor-ctl (the display
      -- panel). Match by EDID description when available so a dock renaming
      -- connectors does not move one monitor's settings onto another. Applied
      -- after the defaults above on config load and again on hotplug, so a
      -- reload settles on the saved choices instead of overriding them.
      local function monitor_state_path()
        local state_home = os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "/tmp") .. "/.local/state")
        return state_home .. "/dotfiles/monitors/settings"
      end
      local function monitor_identity(m)
        local desc = (m.description or ""):gsub("[\t\n]", " ")
        if desc ~= "" then
          return desc
        end
        return m.name
      end
      local function load_monitor_settings()
        local settings = {}
        local file = io.open(monitor_state_path(), "r")
        if not file then
          return settings
        end
        for line in file:lines() do
          local mode, position, scale, transform, mirror, identity =
            line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]+)$")
          if not identity then
            mode, position, scale, transform, identity =
              line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]+)$")
            mirror = ""
          end
          if identity then
            settings[identity] = {
              mode = mode ~= "" and mode or nil,
              position = position ~= "" and position or nil,
              scale = tonumber(scale),
              transform = tonumber(transform),
              mirror = mirror ~= "" and mirror or nil,
            }
          end
        end
        file:close()
        return settings
      end
      local function apply_monitor_settings(only)
        local settings = load_monitor_settings()
        for _, monitor in ipairs(hl.get_monitors()) do
          local saved = settings[monitor_identity(monitor)]
          if saved and (not only or monitor.name == only) then
            local rule = { output = monitor.name }
            if saved.mode then rule.mode = saved.mode end
            if saved.position then rule.position = saved.position end
            if saved.scale then rule.scale = saved.scale end
            if saved.transform then rule.transform = saved.transform end
            if saved.mirror then rule.mirror = saved.mirror end
            hl.monitor(rule)
          end
        end
      end
      apply_monitor_settings(nil)
      hl.on("hyprland.start", function()
        apply_monitor_settings(nil)
      end)
      hl.on("monitor.added", function(monitor)
        apply_monitor_settings(monitor and monitor.name or nil)
      end)

      hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
      hl.env("XCURSOR_SIZE", "24")
      hl.env("NIXOS_OZONE_WL", "1")
      hl.env("QT_QPA_PLATFORM", "wayland")
      hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")

      hl.config({
        general = {
          gaps_in = 5,
          gaps_out = 10,
          border_size = 2,
          col = {
            active_border = theme.accent,
            inactive_border = theme.inactive,
          },
          resize_on_border = true,
          layout = "dwindle",
        },
        decoration = {
          rounding = 6,
          active_opacity = 1.0,
          inactive_opacity = 0.97,
          blur = {
            enabled = true,
            size = 8,
            passes = 2,
            new_optimizations = true,
            xray = false,
            noise = 0.01,
            contrast = 1.0,
            brightness = 0.9,
            vibrancy = 0.1,
          },
          shadow = {
            enabled = true,
            range = 12,
            render_power = 3,
            color = "rgba(00000066)",
          },
        },
        dwindle = {
          preserve_split = true,
          smart_split = false,
        },
        misc = {
          force_default_wallpaper = 0,
          disable_hyprland_logo = true,
          disable_splash_rendering = true,
          focus_on_activate = true,
          -- Let a restarted lock screen take over from one that crashed;
          -- otherwise the session stays locked with nothing to unlock it.
          allow_session_lock_restore = true,
        },
        input = {
          kb_layout = "us",
          follow_mouse = 1,
          sensitivity = 0,
          touchpad = {
            natural_scroll = true,
            tap_to_click = true,
            clickfinger_behavior = true,
            disable_while_typing = false,
          },
        },
        animations = {
          enabled = true,
        },
        gestures = {
          workspace_swipe_distance = 300,
          workspace_swipe_invert = true,
          workspace_swipe_cancel_ratio = 0.5,
          workspace_swipe_create_new = true,
          workspace_swipe_direction_lock = true,
          workspace_swipe_direction_lock_threshold = 10,
          workspace_swipe_min_speed_to_force = 30,
          workspace_swipe_forever = false,
          workspace_swipe_use_r = false,
          close_max_timeout = 1000,
        },
      })

      hl.curve("easeOut", { type = "bezier", points = { { 0.16, 1 }, { 0.3, 1 } } })
      hl.curve("easeIn", { type = "bezier", points = { { 0.7, 0 }, { 0.84, 0 } } })
      hl.animation({ leaf = "global", enabled = true, speed = 10, bezier = "default" })
      hl.animation({ leaf = "border", enabled = true, speed = 5, bezier = "easeOut" })
      hl.animation({ leaf = "windows", enabled = true, speed = 3, bezier = "easeOut" })
      hl.animation({ leaf = "windowsOut", enabled = true, speed = 2, bezier = "easeIn" })
      hl.animation({ leaf = "fade", enabled = true, speed = 3, bezier = "easeOut" })
      hl.animation({ leaf = "workspaces", enabled = true, speed = 3, bezier = "easeOut" })

      if hyprspace_loaded then
        hl.config({
          plugin = {
            overview = {
              panelColor = with_alpha(theme.bg, "88"),
              panelBorderColor = with_alpha(theme.accent, "55"),
              workspaceActiveBackground = with_alpha(theme.surface, "55"),
              workspaceInactiveBackground = with_alpha(theme.bg, "44"),
              workspaceActiveBorder = theme.accent,
              workspaceInactiveBorder = with_alpha(theme.inactive, "88"),
              panelHeight = 200,
              panelBorderWidth = 1,
              workspaceMargin = 12,
              workspaceBorderSize = 2,
              reservedArea = 34,
              centerAligned = 1,
              -- Don't resize windows or push/hide the top bar when opening.
              affectStrut = 0,
              overrideGaps = 0,
              hideRealLayers = 0,
              hideTopLayers = 1,
              hideOverlayLayers = 1,
              disableBlur = 0,
              overrideAnimSpeed = 6.0,
              showNewWorkspace = 1,
              showEmptyWorkspace = 0,
              exitOnClick = 1,
              exitOnSwitch = 1,
              disableGestures = 1,
              exitKey = "Escape",
            },
          },
        })
      end

      -- The dock draws its own glass shelf; Hyprland blurs what sits behind it.
      hl.layer_rule({
        match = { namespace = "^dotfiles-dock$" },
        blur = true,
        ignore_alpha = 0.3,
      })
      hl.layer_rule({
        match = { namespace = "^(dotfiles-dock|dotfiles-dock-preview|dotfiles-dock-apps|dotfiles-dock-genie)$" },
        no_anim = true,
        animation = "none",
      })
      hl.layer_rule({
        match = { namespace = "^omasnap$" },
        no_anim = true,
        animation = "none",
      })

      -- Titlebars on floating windows only (tiled windows stay clean).
      if hyprbars_loaded then
        hl.config({
          plugin = {
            hyprbars = {
              enabled = true,
              bar_height = 28,
              bar_color = with_alpha(theme.surface, "ee"),
              bar_blur = true,
              ["col.text"] = theme.fg,
              bar_title_enabled = true,
              bar_text_font = "JetBrainsMono Nerd Font",
              bar_text_size = 11,
              bar_text_weight = "semibold",
              bar_text_align = "left",
              bar_buttons_alignment = "right",
              bar_part_of_window = true,
              bar_precedence_over_border = false,
              bar_padding = 10,
              bar_button_padding = 6,
              inactive_button_color = with_alpha(theme.inactive, "99"),
              on_double_click = [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']],
            },
          },
        })

        hl.plugin.hyprbars.add_button({
          bg_color = theme.urgent,
          fg_color = theme.bg,
          size = 16,
          icon = "\u{f0156}",
          action = "hyprctl dispatch 'hl.dsp.window.close()'",
        })
        hl.plugin.hyprbars.add_button({
          bg_color = theme.accent,
          fg_color = theme.bg,
          size = 16,
          icon = "\u{f0293}",
          action = [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']],
        })
        hl.plugin.hyprbars.add_button({
          bg_color = theme.inactive,
          fg_color = theme.fg,
          size = 16,
          icon = "\u{f05b3}",
          action = [[hyprctl dispatch 'hl.dsp.window.float({ action = "toggle" })']],
        })

        hl.window_rule({
          name = "no-hyprbars-on-tiled",
          match = { float = false },
          ["hyprbars:no_bar"] = true,
        })

        hl.window_rule({
          name = "no-hyprbars-on-webapps",
          match = { class = ".*-webapp$" },
          ["hyprbars:no_bar"] = true,
        })

        hl.window_rule({
          name = "no-hyprbars-on-webcam-overlay",
          match = { title = "^WebcamOverlay$" },
          ["hyprbars:no_bar"] = true,
        })

        hl.window_rule({
          name = "no-hyprbars-on-omasnap",
          match = { class = "^omasnap$" },
          ["hyprbars:no_bar"] = true,
        })
      end

      -- Shrink and center windows whenever they switch to floating (SUPER+T,
      -- gesture, or app request) if they are currently near-full monitor size.
      hl.on("window.update_state", function(window, changes)
        if not window or not changes or changes.float ~= true then
          return
        end
        local m = window.monitor or hl.get_active_monitor()
        if not m then
          return
        end
        local scale = (m.scale and m.scale > 0) and m.scale or 1
        local mw = m.width / scale
        local mh = m.height / scale
        local w = window.size and window.size.x or mw
        local h = window.size and window.size.y or mh
        if w > mw * 0.72 or h > mh * 0.72 then
          local tw = math.floor(mw * 0.64)
          local th = math.floor(mh * 0.64)
          hl.dispatch(hl.dsp.window.resize({ x = tw, y = th, exact = true }))
          hl.dispatch(hl.dsp.window.center())
        end
      end)

      -- System monitor (SUPER+SHIFT+T): a centred floating terminal.
      hl.window_rule({
        name = "btop-floating",
        match = { class = "^dev\\.dotfiles\\.btop$" },
        float = true,
        center = true,
        size = { "monitor_w*0.64", "monitor_h*0.7" },
      })

      -- Chromium web app windows: tile like any other window instead of
      -- opening floating with a title bar.
      hl.window_rule({
        name = "webapps-tiled",
        match = { class = ".*-webapp$" },
        tile = true,
      })

      -- Webcam preview shown by screenrec while recording: borderless,
      -- floating, pinned and never stealing focus or dimming the screen.
      hl.window_rule({
        name = "webcam-overlay",
        match = { title = "^WebcamOverlay$" },
        float = true,
        pin = true,
        no_initial_focus = true,
        no_dim = true,
        border_size = 0,
        rounding = 0,
        no_anim = true,
        animation = "none",
      })

      local mod = "SUPER"

      -- Apps and shell
      hl.bind("ALT + SPACE", hl.dsp.exec_cmd("superwhisper record"))
      hl.bind(mod .. " + RETURN", hl.dsp.exec_cmd("${ghostty}"))
      hl.bind(mod .. " + SHIFT + RETURN", hl.dsp.exec_cmd("zen-beta"))
      hl.bind(mod .. " + SHIFT + X", hl.dsp.exec_cmd("${webapp} x-webapp https://x.com/"))
      if hyprspace_loaded then
        hl.bind(mod .. " + G", function()
          hl.plugin.overview.toggle()
        end)
      end
      hl.bind(mod .. " + SPACE", hl.dsp.exec_cmd("${qs} -c main ipc call launcher toggle"))
      hl.bind(mod .. " + SHIFT + V", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle clipboard"))
      hl.bind(mod .. " + ALT + R", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle reminders"))
      hl.bind(mod .. " + CTRL + ALT + T", hl.dsp.exec_cmd("${reminder} now"))
      hl.bind(mod .. " + SLASH", hl.dsp.exec_cmd("${qs} -c main ipc call cheatsheet toggle"))
      hl.bind(mod .. " + CTRL + T", hl.dsp.exec_cmd("${qs} -c main ipc call launcher themes"))
      hl.bind(mod .. " + C", hl.dsp.exec_cmd("${qs} -c main ipc call quicksettings toggle"))
      hl.bind(mod .. " + SHIFT + M", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle monitor"))
      hl.bind(mod .. " + ALT + S", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle speedtest"))
      hl.bind(mod .. " + ALT + C", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle world-clock"))
      hl.bind(mod .. " + ALT + A", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle agents"))
      hl.bind(mod .. " + ALT + D", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle dock"))
      hl.bind(mod .. " + ALT + SHIFT + D", hl.dsp.exec_cmd("${qs} -c main ipc call plugins call dock toggleEnabled"))
      hl.bind(mod .. " + N", hl.dsp.exec_cmd("${qs} -c main ipc call notifications center"))
      hl.bind(mod .. " + SHIFT + N", hl.dsp.exec_cmd("${qs} -c main ipc call notifications dnd"))
      hl.bind(mod .. " + ALT + N", hl.dsp.exec_cmd("${qs} -c main ipc call notifications showHistory"))
      hl.bind(mod .. " + CTRL + N", hl.dsp.exec_cmd("${qs} -c main ipc call notifications keyboard"))

      -- Windows and session
      hl.bind(mod .. " + W", hl.dsp.window.close())
      hl.bind(mod .. " + F", hl.dsp.window.fullscreen())
      hl.bind(mod .. " + M", hl.dsp.exec_cmd([[[ "$(${qs} -c main ipc call plugins call dock minimizeActive)" = ok ] || ${windowMinimize}]]))
      hl.bind(mod .. " + T", hl.dsp.window.float({ action = "toggle" }))
      hl.bind(mod .. " + ESCAPE", hl.dsp.exec_cmd("${lockScreen}"))
      hl.bind(mod .. " + SHIFT + ESCAPE", hl.dsp.exec_cmd("${qs} -c main ipc call power toggle"))
      -- Hyprland 0.57 crashes on exit while a window is being captured, as the
      -- dock does for its previews, and the watchdog then starts it again. A
      -- capture is over within a second. The shell's Log Out waits likewise.
      hl.bind(mod .. " + SHIFT + Q", hl.dsp.exec_cmd([[sleep 1.2; hyprctl dispatch 'hl.dsp.exit()']]))
      hl.bind("PRINT", hl.dsp.exec_cmd("${screenshot}"))
      hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd("${screenshot}"))
      hl.bind(mod .. " + PRINT", hl.dsp.exec_cmd("${screenshot} region"))
      hl.bind("SHIFT + PRINT", hl.dsp.exec_cmd("${screenshot} screen"))
      hl.bind(mod .. " + SHIFT + PRINT", hl.dsp.exec_cmd("${screenshot} text"))
      hl.bind(mod .. " + ALT + PRINT", hl.dsp.exec_cmd("${screenshot} color"))

      -- Workspaces
      for i = 1, 9 do
        hl.bind(mod .. " + " .. i, hl.dsp.focus({ workspace = tostring(i) }))
        hl.bind(mod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = tostring(i), follow = false }))
      end

      -- Focus
      hl.bind(mod .. " + H", hl.dsp.focus({ direction = "l" }))
      hl.bind(mod .. " + J", hl.dsp.focus({ direction = "d" }))
      hl.bind(mod .. " + K", hl.dsp.focus({ direction = "u" }))
      hl.bind(mod .. " + L", hl.dsp.focus({ direction = "r" }))

      -- Swap windows
      hl.bind(mod .. " + SHIFT + H", hl.dsp.window.swap({ direction = "l" }))
      hl.bind(mod .. " + SHIFT + J", hl.dsp.window.swap({ direction = "d" }))
      hl.bind(mod .. " + SHIFT + K", hl.dsp.window.swap({ direction = "u" }))
      hl.bind(mod .. " + SHIFT + L", hl.dsp.window.swap({ direction = "r" }))

      -- Layout
      hl.bind(mod .. " + ALT + J", hl.dsp.layout("togglesplit"))

      -- Terminals and tools
      hl.bind(mod .. " + ALT + RETURN", hl.dsp.exec_cmd("${ghostty} -e tmux new-session -A -s Work"))
      hl.bind(mod .. " + SHIFT + F", hl.dsp.exec_cmd("${fileManager}"))
      hl.bind(mod .. " + SHIFT + T", hl.dsp.exec_cmd("${ghostty} --class=dev.dotfiles.btop -e ${btop}"))
      hl.bind(mod .. " + SHIFT + D", hl.dsp.exec_cmd("${ghostty} -e ${podman-tui}"))

      -- Wi-Fi and Bluetooth
      hl.bind(mod .. " + CTRL + W", hl.dsp.exec_cmd("${ghostty} -e ${nmtui}"))
      hl.bind(mod .. " + ALT + W", hl.dsp.exec_cmd("${qs} -c main ipc call plugins toggle wifi-qr"))
      hl.bind(mod .. " + CTRL + B", hl.dsp.exec_cmd("${ghostty} -e ${bluetui}"))

      -- Screen recording
      hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("${screenrec}"))

      -- Mouse
      hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
      hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

      -- Touchpad gestures
      -- 3-finger horizontal: 1:1 workspace swipe.
      hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
      -- 3-finger up/down: launcher / quick settings.
      hl.gesture({
        fingers = 3,
        direction = "up",
        action = function()
          hl.dispatch(hl.dsp.exec_cmd("${qs} -c main ipc call launcher toggle"))
        end,
      })
      hl.gesture({
        fingers = 3,
        direction = "down",
        action = function()
          hl.dispatch(hl.dsp.exec_cmd("${qs} -c main ipc call quicksettings toggle"))
        end,
      })
      -- 4-finger horizontal: carry the active window to the neighbour workspace.
      hl.gesture({
        fingers = 4,
        direction = "left",
        action = function()
          hl.dispatch(hl.dsp.window.move({ workspace = "r-1" }))
        end,
      })
      hl.gesture({
        fingers = 4,
        direction = "right",
        action = function()
          hl.dispatch(hl.dsp.window.move({ workspace = "r+1" }))
        end,
      })
      -- 4-finger vertical: fullscreen down, float/tile up with Super held.
      hl.gesture({ fingers = 4, direction = "down", action = "fullscreen" })
      hl.gesture({ fingers = 4, direction = "up", mods = "SUPER", action = "float", mode = "toggle" })
      if hyprspace_loaded then
        -- 4-finger swipe up toggles the workspace overview.
        hl.gesture({
          fingers = 4,
          direction = "up",
          action = function()
            hl.plugin.overview.toggle()
          end,
        })
      end
      -- 4-finger pinch: live cursor zoom anchored at the pointer.
      hl.gesture({
        fingers = 4,
        direction = "pinch",
        action = "cursor_zoom",
        zoom_level = 1,
        mode = "live",
      })

      -- Media and brightness keys
      hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("${wpctl} set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
      hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("${wpctl} set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { locked = true, repeating = true })
      hl.bind("XF86AudioMute", hl.dsp.exec_cmd("${wpctl} set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
      hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("${brightnessctl} set +5% && ${qs} -c main ipc call osd brightness"), { locked = true, repeating = true })
      hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("${brightnessctl} set 5%- && ${qs} -c main ipc call osd brightness"), { locked = true, repeating = true })
      hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("${playerctl} play-pause"), { locked = true })
      hl.bind("XF86AudioNext", hl.dsp.exec_cmd("${playerctl} next"), { locked = true })
      hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("${playerctl} previous"), { locked = true })
    '';
  };
}
