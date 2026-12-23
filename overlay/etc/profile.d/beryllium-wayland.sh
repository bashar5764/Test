# Wayland, Phosh desktop session, & touch defaults for Xiaomi Poco F1 (Adreno 630 / Freedreno)
export XDG_CURRENT_DESKTOP="${XDG_CURRENT_DESKTOP:-Phosh:GNOME}"
export XDG_SESSION_DESKTOP="${XDG_SESSION_DESKTOP:-phosh}"
export XDG_SESSION_TYPE="${XDG_SESSION_TYPE:-wayland}"
export MOZ_ENABLE_WAYLAND=1
export MOZ_USE_XINPUT2=1
export QT_QPA_PLATFORM="wayland;xcb"
export GDK_BACKEND="wayland,x11"
export SDL_VIDEODRIVER="wayland"
export CLUTTER_BACKEND="wayland"
export WLR_RENDERER="gles2"
