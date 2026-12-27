# CinoIsland

A SwiftUI chat companion with an ActivityKit Live Activity designed for a compact cat-and-clock pill and an expanded assistant preview.

## Build

```sh
brew install xcodegen
xcodegen generate --spec ios/cinoisland.yml
xcodebuild -project ios/CinoIsland.xcodeproj -scheme CinoIsland -sdk iphoneos -configuration Release CODE_SIGNING_ALLOWED=NO build
```

## AI backend

The app expects a private backend with:

- `POST /chat`
- JSON request: `{"messages":[{"id":"…","role":"user","content":"…"}]}`
- JSON response: `{"reply":"…"}`
- Optional app authentication via `X-App-Key`

Provider credentials belong on the backend, not in the IPA. A ChatGPT subscription does not provide API access; connecting an OpenAI model requires a separately configured API backend.

## Dynamic Island

The app uses ActivityKit and a WidgetKit Live Activity. The OS decides where it appears. On iPad, Live Activities are supported, but a Dynamic Island presentation is only guaranteed on hardware/system configurations that expose one. A MobileGestalt layout change alone doesn't create a documented third-party drawing API. Test on the modified iPad before relying on the island UI.
