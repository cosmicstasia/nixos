# Hyprland tiling compositor configuration and key bindings (Lua config).
{ config, lib, pkgs, ... }:
let
  ghostty = "${pkgs.ghostty}/bin/ghostty";
  nautilus = "${pkgs.nautilus}/bin/nautilus";
  qs = "${pkgs.quickshell}/bin/qs";
  lockScreen = "${pkgs.callPackage ../../pkgs/lock-screen.nix { }}/bin/lock-screen";
  screenshot = "${pkgs.callPackage ../../pkgs/screenshot.nix { }}/bin/screenshot";
  screenrec = "${pkgs.callPackage ../../pkgs/screenrec.nix { }}/bin/screenrec";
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
    plugins = [ pkgs.hyprlandPlugins.hyprexpo ];

    extraConfig = ''
      local theme = dofile((os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/theme.lua")

      -- hyprpm-style plugins are declared just above this block; on the first
      -- config pass they are not loaded yet and Hyprland restarts the parse.
      local hyprexpo_loaded = false
      for _, plugin in ipairs(hl.get_loaded_plugins()) do
        if plugin.name == "hyprexpo" then
          hyprexpo_loaded = true
          break
        end
      end

      hl.monitor({
        output = "",
        mode = "preferred",
        position = "auto",
        scale = 1,
      })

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

      if hyprexpo_loaded then
        hl.config({
          plugin = {
            hyprexpo = {
              columns = 3,
              rows = 3,
              gaps_in = 6,
              gaps_out = 14,
              bg_col = theme.bg,
              workspace_method = "center current",
              wallpaper_bg = 1,
              tile_rounding = 6,
              border_width = 2,
              border_color = theme.inactive,
              border_color_current = theme.accent,
              border_color_focus = theme.fg,
              border_color_hover = theme.fg,
              label_enable = 1,
              label_text_mode = "id",
              label_position = "top-right",
              show_workspace_numbers = 1,
              label_font_family = "JetBrainsMono Nerd Font",
              label_font_size = 16,
              label_font_bold = 1,
              keynav_enable = 1,
              number_key_mode = "workspace",
              keynav_wrap_h = 1,
              keynav_wrap_v = 1,
              cancel_key = "escape",
              show_cursor = 1,
              drag_drop_enable = 1,
            },
          },
        })
      end

      local mod = "SUPER"

      -- Apps and shell
      hl.bind("ALT + SPACE", hl.dsp.exec_cmd("superwhisper record"))
      hl.bind(mod .. " + RETURN", hl.dsp.exec_cmd("${ghostty}"))
      hl.bind(mod .. " + SHIFT + RETURN", hl.dsp.exec_cmd("zen-beta"))
      if hyprexpo_loaded then
        hl.bind(mod .. " + G", function()
          hl.plugin.hyprexpo.expo("toggle")
        end)
        hl.define_submap("hyprexpo", function()
          hl.bind("left", function() hl.plugin.hyprexpo.kb_focus("left") end)
          hl.bind("right", function() hl.plugin.hyprexpo.kb_focus("right") end)
          hl.bind("up", function() hl.plugin.hyprexpo.kb_focus("up") end)
          hl.bind("down", function() hl.plugin.hyprexpo.kb_focus("down") end)
          hl.bind("h", function() hl.plugin.hyprexpo.kb_focus("left") end)
          hl.bind("l", function() hl.plugin.hyprexpo.kb_focus("right") end)
          hl.bind("k", function() hl.plugin.hyprexpo.kb_focus("up") end)
          hl.bind("j", function() hl.plugin.hyprexpo.kb_focus("down") end)
          hl.bind("return", function() hl.plugin.hyprexpo.kb_confirm() end)
          hl.bind("escape", function() hl.plugin.hyprexpo.expo("cancel") end)
        end)
      end
      hl.bind(mod .. " + SPACE", hl.dsp.exec_cmd("${qs} -c main ipc call launcher toggle"))
      hl.bind(mod .. " + SHIFT + V", hl.dsp.exec_cmd("${qs} -c main ipc call launcher clipboard"))
      hl.bind(mod .. " + SLASH", hl.dsp.exec_cmd("${qs} -c main ipc call cheatsheet toggle"))
      hl.bind(mod .. " + CTRL + T", hl.dsp.exec_cmd("${qs} -c main ipc call launcher themes"))
      hl.bind(mod .. " + C", hl.dsp.exec_cmd("${qs} -c main ipc call quicksettings toggle"))
      hl.bind(mod .. " + N", hl.dsp.exec_cmd("${qs} -c main ipc call notifications center"))
      hl.bind(mod .. " + SHIFT + N", hl.dsp.exec_cmd("${qs} -c main ipc call notifications dnd"))

      -- Windows and session
      hl.bind(mod .. " + W", hl.dsp.window.close())
      hl.bind(mod .. " + F", hl.dsp.window.fullscreen())
      hl.bind(mod .. " + T", hl.dsp.window.float({ action = "toggle" }))
      hl.bind(mod .. " + ESCAPE", hl.dsp.exec_cmd("${lockScreen}"))
      hl.bind(mod .. " + SHIFT + ESCAPE", hl.dsp.exec_cmd("${qs} -c main ipc call power toggle"))
      hl.bind(mod .. " + SHIFT + Q", hl.dsp.exit())
      hl.bind("PRINT", hl.dsp.exec_cmd("${screenshot} edit"))
      hl.bind(mod .. " + PRINT", hl.dsp.exec_cmd("${screenshot} region"))
      hl.bind("SHIFT + PRINT", hl.dsp.exec_cmd("${screenshot} screen"))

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
      hl.bind(mod .. " + SHIFT + F", hl.dsp.exec_cmd("${nautilus}"))
      hl.bind(mod .. " + SHIFT + D", hl.dsp.exec_cmd("${ghostty} -e ${podman-tui}"))

      -- Wi-Fi and Bluetooth
      hl.bind(mod .. " + CTRL + W", hl.dsp.exec_cmd("${ghostty} -e ${nmtui}"))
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
      if hyprexpo_loaded then
        -- 4-finger swipe up opens the workspace overview.
        hl.plugin.hyprexpo.gesture({
          fingers = 4,
          direction = "up",
          action = "expo",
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
