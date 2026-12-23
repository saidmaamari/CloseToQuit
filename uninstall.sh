#!/bin/zsh
# Removes CloseToQuit completely.
pkill -x CloseToQuit 2>/dev/null
rm -rf "$HOME/Applications/CloseToQuit.app" "$HOME/.config/close-to-quit" "$HOME/Library/Logs/CloseToQuit.log"
defaults delete local.closetoquit 2>/dev/null
echo "Removed. Also remove CloseToQuit from System Settings → Privacy & Security → Accessibility,"
echo "and from System Settings → General → Login Items if it is still listed."
