# QuietGPT brand

The logo, type, drawings, videos and images of QuietGPT. To see everything, start a server in this folder and open the page:

```sh
python3 -m http.server 8766 --bind 127.0.0.1 --directory brand
```

Then open `http://127.0.0.1:8766`.

| Folder | Content |
|---|---|
| `logo/` | Logo, name and both together in black and white (SVG). Metal and ASCII versions with a transparent background (PNG). |
| `video/` | Launch film, wide and vertical, and nine loops. MP4, 60 frames per second, no sound. `quietgpt-3d-film.mp4` (vertical) and `quietgpt-3d-film-wide.mp4` (horizontal) are the 3D film from Blender, 30 frames per second. |
| `gif/` | The metal lock, the logo turn and the name as GIF. |
| `art/` | Phone and desktop wallpapers, link preview, banner and poster. |
| `art/drawings/` | Nine drawings, each in metal and in ASCII, with a transparent background. |
| `fonts/` | Geist, with its license. |
| `engine.js` | The WebGL code that draws the metal and the ASCII. |
| `studio/` | The scripts that make all the files. |

## Rules

- The logo is a 5 by 5 grid. Keep one pixel of empty space on each side.
- Do not round the corners, add a colour or add a gap between the pixels.
- Use black, white, `#161616` and `#A3A3A3`. Blue and red are only for the app.
- Geist is for words. SF Mono is for data.
- Objects keep a solid shape. Only the light on the metal moves.
- Write QuietGPT as one word.
- Web search and connected tools use the network. Say that when you write about them.

## Make the files again

You need macOS, Node.js, ffmpeg, the Swift compiler and Google Chrome.

```sh
node brand/studio/logos.mjs
node brand/studio/render.mjs stills
node brand/studio/render.mjs clip lock-metal
```

The first command makes the SVG logos. The second makes the images. The third makes one video. The video names are in `studio/clips.js`.

To add a drawing, add its pixels to `DRAWINGS` in `engine.js` and its name to `NAMES` in `studio/clips.js`.
