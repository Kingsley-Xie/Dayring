# Third-Party Notices

Dayring has **zero third-party Swift/code dependencies** and relies strictly on native Apple macOS system frameworks (SwiftUI, AppKit, Metal, AVFoundation, CoreLocation, UserNotifications, SQLite3).

## Bundled Visual Textures

- `Resources/earth_day.jpg`, `Resources/earth_night.png`, `Resources/earth_specular.jpg`
  - Source: NASA Earth Observatory — *Blue Marble: Next Generation* & *Black Marble*
  - License: Public Domain (NASA media usage guidelines).

## Audio Assets (Prebuilt Releases Only)

- `completion.wav` and `timejump.wav` included in official prebuilt macOS release bundles are royalty-free sound effects licensed from **Pixabay** under the [Pixabay Content License](https://pixabay.com/service/license-summary/).
- In compliance with Pixabay's license terms prohibiting standalone redistribution of raw media files, these two `.wav` files are excluded from the source code repository via `.gitignore`.
- When building from source without those files, Dayring automatically synthesizes clean fallback audio effects via pure DSP (`SoundFeedback.swift`) with no missing-asset errors.
