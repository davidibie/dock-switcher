# Native Swift demo and recording guide

Record the actual v2.0.14-beta installed app using a clean test desktop and generic apps. Hide notifications, personal account names, browser tabs, and private information. Keep the menu bar and Dock visible; use two test Spaces with sample profiles and confirm the original Dock first.

| Time | Shot |
|---|---|
| 0–2 s | Open the Dock Switcher menu-bar picker; show School and Work profiles. |
| 2–5 s | Select School and allow the Dock to refresh; show the resulting layout. |
| 5–8 s | Open Manage profiles; show simple app lists and desktop bindings. |
| 8–12 s | Close the editor, enable Auto-switch with Spaces, move to the assigned Work desktop, and hold the final Dock on screen. |

Do not accelerate the switching interval to imply an unmeasured visual speed. If switching takes longer than the allotted time, record a slightly longer take and use a truthful excerpt.

On macOS use Shift-Command-5 to record selected portion. Save the input as `native-demo.mov` in the repository root. Install ffmpeg separately if needed. From the root, generate a 12-second GIF using a bounded palette and lower frame rate; loop through smaller settings if it exceeds 3 MB (decimal):

```bash
mkdir -p docs
for spec in '800:12:128' '680:10:96' '560:8:64' '420:6:48'; do
  IFS=: read -r width fps colors <<< "$spec"
  ffmpeg -hide_banner -loglevel error -y -i native-demo.mov -t 12 \
    -filter_complex "fps=${fps},scale=${width}:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=${colors}:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" \
    -loop 0 docs/native-demo.gif
  bytes=$(wc -c < docs/native-demo.gif)
  if [ "$bytes" -lt 3000000 ]; then break; fi
done
test "$(wc -c < docs/native-demo.gif)" -lt 3000000
```

After viewing and verifying the real recording, replace the pending-demo sentence in the README with:

```markdown
![Dock Switcher Swift: manual profiles, editor, and auto-switching](docs/native-demo.gif)
```

If the size check fails, reduce width or frame rate again or shorten the captured area. Do not publish the GIF until reviewed. The legacy GIF is retained as historical documentation only.
