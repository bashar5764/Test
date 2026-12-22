# Wayland & touch defaults for Xiaomi Poco F1 (Adreno 630 / Freedreno)
export MOZ_ENABLE_WAYLAND=1
export MOZ_USE_XINPUT2=1
export QT_QPA_PLATFORM="wayland;xcb"
export GDK_BACKEND="wayland,x11"
export SDL_VIDEODRIVER="wayland"
export CLUTTER_BACKEND="wayland"
export WLR_RENDERER="gles2"
