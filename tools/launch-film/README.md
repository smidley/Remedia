# Launch film

How `Remedia/Remedia/RemediaLaunchClip-1080.mp4` and `-2160.mp4` are made from the 24 fps artwork
(`Branding/remedia_play_triangle_unfold_aligned_4k.mp4`). Paths inside the scripts are those of
the run on 2026-11-22: change them before running again.

1. Crop the part of the picture that moves (Apple's interpolator takes about 2 million pixels):
   `ffmpeg -i <artwork> -vf crop=1280:1600:1276:360 -c:v prores_ks -profile:v 3 crop24.mov`
2. `swiftc -O -swift-version 5 -o interpolate interpolate.swift && ./interpolate crop24.mov crop120.mov`:
   120 fps with VideoToolbox's low-latency frame interpolation.
3. `python3 compose.py`: the full 4K frames at 120 fps. Outside the window, and wherever nothing
   moves, frames are cross-faded; inside, Apple's motion is added (its own colour shift cancels).
   The output is RGB: a YUV intermediate rounds the near-black background unevenly.
4. `python3 package.py`: the timing, the paint echoes and the encodes, with the approved
   three-note soundtrack copied in from `Remedia-Three-Notes.mp4`, the approved preview (not in the repository).

Check the result frame to frame (`signalstats` YDIF) and on the simulator with
`SIMCTL_CHILD_REMEDIA_LAUNCH_CLIP=sound`.
