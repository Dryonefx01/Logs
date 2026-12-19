FFmpeg 9.1 final-integration staging worktree

Original source (left untouched): /home/DryoneFX/ffmpeg-n91
Staging worktree: /home/DryoneFX/ffmpeg-n91-final
Branch: ffmpeg-n91-final
Base commit: 74e4393595cf2b5857f0da925c4e0dd74ea306e5

Included:
- Tested modified libavfilter/vf_scale_d3d11.c
- Clean upstream libavfilter/vsrc_ddagrab.c from HEAD (DXGI_DIAG_V2 removed)
- Existing upstream Makefile registration for both filters

Not performed:
- No make, configure, make clean, or make distclean
- No changes to the original source worktree
- No changes to compiler flags or dependency installation

Review the patch files before configuring or compiling the staged tree.
