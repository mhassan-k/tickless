# Layout of the disk image window, read by dmgbuild (see scripts/make-dmg.sh).
# Keep the positions in step with scripts/make-dmg-background.swift.
import os.path

application = defines["app"]

volume_name = "Tickless"
format = "UDZO"
filesystem = "HFS+"

files = [application]
symlinks = {"Applications": "/Applications"}

background = defines["background"]
window_rect = ((240, 180), (640, 428))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False

arrange_by = None
icon_size = 128
text_size = 13
label_pos = "bottom"
icon_locations = {
    os.path.basename(application): (170, 186),
    "Applications": (470, 186),
}
