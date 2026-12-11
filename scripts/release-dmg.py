"""Finder layout loaded by dmgbuild on the release Mac."""

application = defines["app"]  # noqa: F821 — provided by dmgbuild
format = "ULFO"
files = [application]
symlinks = {"Applications": "/Applications"}
background = "builtin-arrow"
window_rect = ((100, 100), (640, 280))
icon_size = 112
text_size = 14
icon_locations = {"ExactWhisper.app": (140, 120), "Applications": (500, 120)}
