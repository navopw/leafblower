"""What the disk image looks like, for dmgbuild. Run from the root of the repository."""

files = ["build/Leafblower.app"]
symlinks = {"Applications": "/Applications"}
icon = "build/Leafblower.app/Contents/Resources/Leafblower.icns"

background = "assets/dmg/background.png"
# The title bar takes about 30 points of this.
window_rect = ((200, 160), (720, 462))
icon_size = 128
text_size = 13
# On the glass cards in the picture.
icon_locations = {"Leafblower.app": (190, 196), "Applications": (530, 196)}

# Any Mac that runs the app can read both.
format = "ULFO"
filesystem = "APFS"
