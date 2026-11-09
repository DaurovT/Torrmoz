# dmgbuild settings for the TorrMoz installer (design: DMG on the canvas).
# Finder draws the icons; the background only has the title and the arrow.
app = defines["app"]  # noqa: F821 (provided by dmgbuild)
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {"TorrMoz.app": (150, 205), "Applications": (450, 205)}
background = defines["background"]  # noqa: F821
window_rect = ((240, 200), (600, 422))  # 400 px of content + title bar
default_view = "icon-view"
icon_size = 128
text_size = 12
show_icon_preview = False
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
format = "UDZO"
volume_name = "TorrMoz"
