#!/bin/sh
# Routing check only: consume one request and return fixed text. Never read or send the WAV.
IFS= read -r request || exit 1
printf '%s\n' '{"version":1,"text":"ExactWhisper sample plugin is working."}'
