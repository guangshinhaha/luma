"""Finder layout for the Luma installer, read by dmgbuild."""
format = "UDZO"
files = ["dist/Luma.app"]
symlinks = {"Applications": "/Applications"}
icon = "dist/Luma.app/Contents/Resources/Luma.icns"
background = ".local/Installer.png"
window_rect = ((150, 120), (660, 440))
icon_size = 108
text_size = 14
icon_locations = {"Luma.app": (174, 190), "Applications": (486, 190)}
default_view = "icon-view"
show_toolbar = False
show_sidebar = False
