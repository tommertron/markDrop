#!/bin/bash
# Run by launchd agent com.mrclaude.markdrop-release in Tom's GUI session (unlocked keychain).
LOG="$HOME/coding/markDrop/dist-release.log"
{
  echo "=== $(date '+%Y-%m-%d %H:%M:%S') release build start ==="
  export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
  if "$HOME/coding/markDrop/build.sh"; then echo "RESULT ok"; else echo "RESULT failed"; fi
} >> "$LOG" 2>&1
