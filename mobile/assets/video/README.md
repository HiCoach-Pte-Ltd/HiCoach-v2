# The welcome video

Put the looping clip for the sign-in screen here as `welcome.mp4`. The app plays it,
muted and looping, behind "Coach more. Chase less." When the file is missing, the
screen shows its plain Ink background instead (see `lib/features/auth/welcome_video.dart`).

What the clip needs (docs/requirements.md, open decision 15):

- A real coach on court mid-lesson: HiCoach's own footage, with the coach's written
  permission. No stock footage.
- 8 to 15 seconds, loops cleanly, portrait (9:16), no sound needed.
- H.264 MP4, under about 4 MB, so the app stays small.
