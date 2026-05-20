# PathKit iOS SDK

Deferred deep links and mobile attribution for iOS. The Branch replacement that lets you sign up with a credit card and ship today.

## Install

### Swift Package Manager (recommended)

In Xcode: **File → Add Package Dependencies… → `https://github.com/path-kit/pathkit-ios`**.

Or in your `Package.swift`:

```swift
.package(url: "https://github.com/path-kit/pathkit-ios", from: "0.1.0")
```

### CocoaPods

```ruby
pod 'PathKit', '~> 0.1'
```

## Configure

```swift
import PathKit

@main
struct MyApp: App {
    init() {
        PathKit.shared.configure(
            apiKey: "pk_live_app_xxx",
            appId: "app_xxx"
        )
    }
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { url in
                    PathKit.shared.handle(url: url, source: .directDeepLink)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { ua in
                    if let url = ua.webpageURL {
                        PathKit.shared.handle(url: url, source: .directDeepLink)
                    }
                }
                .task {
                    PathKit.shared.onDeepLink { event in
                        // route to the right screen based on event.code / event.data
                    }
                    try? await PathKit.shared.matchInstall()
                }
        }
    }
}
```

## Universal Links setup

Add to your app's `Signing & Capabilities → Associated Domains`:

```
applinks:go.pathkit.dev
```

That's it — PathKit hosts the AASA at `https://go.pathkit.dev/.well-known/apple-app-site-association` and aggregates all customer apps automatically.

Then visit `https://pathkit.dev/diagnose`, paste your bundle ID, and we'll probe AASA + your custom URL scheme live and tell you what's broken.

## Share content (Branch Universal Object equivalent)

```swift
Task {
    try await PathKit.shared.share(
        .init(title: "Margherita Pizza",
              description: "Joe shared a recipe",
              imageURL: URL(string: "https://example.com/pizza.jpg"),
              canonicalURL: URL(string: "https://recipes.example/pizza"),
              data: ["recipe_id": .init("r42")]),
        from: viewController
    )
}
```

The SDK creates the link and presents `UIActivityViewController` for the native share sheet.

## Privacy Manifest

PathKit ships a `PrivacyInfo.xcprivacy` declaring:
- No cross-app/website tracking (`NSPrivacyTracking = false`)
- Required-reason API: `NSPrivacyAccessedAPICategoryUserDefaults` for the first-launch flag + install ID
- Collected data types: anonymous device ID + product interaction, used solely for app functionality + analytics, not linked to identity, not used for tracking

That's bundled into the SDK target so it composes into the host app's aggregated privacy report automatically. No setup needed.

## License

MIT
