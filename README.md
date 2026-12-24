# SuperMacaw for iOS · Beta 0.1.1

## What is SuperMacaw?

[SuperMacaw](https://supermacaw.com) helps founders run partner programs for websites and mobile apps. Founders can follow a referral through signup, subscription revenue and commission. Partners can check which sales earned them a reward.

This Swift package connects a Universal Link or explicit referral code to a first open and a signed-in account. Your backend confirms the account. Verified transactions from RevenueCat, Superwall or your own payment service determine the sale.

Use this SDK under the [SuperMacaw SDK License](LICENSE). SuperMacaw accounts may test. Live events require active paid coverage, a live program and valid keys.

> **Service availability**
>
> Mobile support has not yet been deployed to SuperMacaw’s production API. You can install the SDK and build the example now. Live and test requests to the hosted service require the rollout and a brand with mobile tracking enabled. New beta versions may change the API.

Track partner referrals from SwiftUI or UIKit with a Swift actor, Universal Links and explicit deferred handoff. The package uses Foundation and App Tracking Transparency with no external dependencies.

## Install with Swift Package Manager

Use Swift tools 5.9 or later and iOS 15 or later. In Xcode, [add a package dependency](https://developer.apple.com/documentation/xcode/adding-package-dependencies-to-your-app) using `https://github.com/heyalizaid/supermacaw-swift.git`. Select **Exact Version** and enter `0.1.1`. Add the **SuperMacaw** product to your app target. For a local checkout, choose **Add Local** and select this directory.

For a Swift package, include the pinned dependency in your manifest.

```swift
.package(url: "https://github.com/heyalizaid/supermacaw-swift.git", exact: "0.1.1")
```

Add `.product(name: "SuperMacaw", package: "supermacaw-swift")` to your target dependencies. The package is intended for iOS. The macOS deployment target supports host-side package tests.

## Start after consent

Set `NSUserTrackingUsageDescription` and request tracking authorization when the app is active. A denial leaves the app usable. Keep one client in your shared app state. Omit `linkHost` if you only use explicit handoff and referral codes.

```swift
import AppTrackingTransparency
import Foundation
import SuperMacaw

@MainActor
func beginAttribution(initialLink: URL?) async throws -> SuperMacaw? {
    guard await ATTrackingManager.requestTrackingAuthorization() == .authorized else {
        return nil
    }
    let client = try SuperMacaw(
        publishableKey: "YOUR_PUBLIC_APP_KEY",
        linkHost: "links.example.com",
        test: true
    )
    _ = try await client.start(url: initialLink)
    return client
}
```

Pass later URLs to `try await client.handleURL(url)` from SwiftUI’s `onOpenURL`. For UIKit use the webpage URL from the browsing activity in the app or scene delegate, including the launch connection options. An unrelated route returns `nil`. Navigation stays under your app’s control.

```swift
// On explicit referral entry, before signing the account
try await client.redeem(codeOrClickID)

// In successful login or registration callbacks
try await client.identify(accountID)
if accountJustCreated { try await client.signup(accountID) }
let id = try await client.installId()
try await yourAuthenticatedAPI.bindInstallation(id)

// Optional named observation, without arbitrary metadata
try await client.track("tutorial.completed")
```

Handle `AttributionError` separately from your app’s authentication and checkout errors. Failures never need to block app access. Serialized requests preserve order, and `start` coalesces concurrent startup calls. The client uses an ephemeral HTTPS session with cookies and redirects disabled.

## Run the SwiftUI test app

The [0.1.0 build checks](https://github.com/heyalizaid/supermacaw-swift/actions/runs/51567611508) ran eight tests on Linux and macOS, built the package for the iOS simulator and type-checked the [SwiftUI example](Examples/PartnerDemo/PartnerDemo.swift). Test Universal Links, permission changes and post-install handoff on a signed device before launch.

Run `swift test` on a Mac. In `Examples/PartnerDemo` run `xcodegen generate` with [XcodeGen](https://github.com/yonaskolb/XcodeGen) installed, then open the generated project. Alternatively, copy `PartnerDemo.swift` into a new iOS 15 SwiftUI project as its only app entry point. Link the local package and add `NSUserTrackingUsageDescription`.

Set `SUPERMACAW_KEY` and optionally `SUPERMACAW_HOST` as environment variables in the local run scheme. Choose a signing team and your own bundle ID for a real device. The demo uses test mode and a sample account. Try the dashboard reference or click UUID, signup and tutorial completion. No merchant credentials or live backend are included.

## Link a domain you control

Copy the **publishable key** from the app’s dashboard. Use its optional `linkHost` as a bare hostname without a scheme, wildcard, port or path. Only the exact host and exact key match.

```text
https://links.example.com/sm/PUBLIC_KEY?ref=PARTNER_REFERENCE
```

The operating system opens the installed app after domain verification. If a browser receives the request, redirect that app path to `https://api.supermacaw.com/api/mobile/r/PUBLIC_KEY?ref=ENCODED_REFERENCE`. Fix the origin and app key on your server. Forward just one validated reference, URL-encoded. Leave the store selection to SuperMacaw.

On the link host, serve `/.well-known/apple-app-site-association` over HTTPS with JSON content and no redirect. Replace the app prefix, bundle ID and app key. Merge with existing paths and preserve unrelated application associations.

```json
{
  "applinks": {
    "details": [{
      "appIDs": ["APP_PREFIX.com.example.mobile"],
      "components": [{ "/": "/sm/PUBLIC_KEY" }]
    }]
  }
}
```

Enable Associated Domains for your signing profile and add `applinks:links.example.com` to the iOS target. See [Apple’s associated domains guide](https://developer.apple.com/documentation/xcode/supporting-associated-domains).

### Recover a referral after the App Store

iOS does not guarantee a referral survives an App Store download. Offer one of these paths before the account is verified.

- Ask the customer to reopen the original Universal Link.
- Let them enter a partner code. Call `redeem(code)` on explicit submission.
- For an authenticated website handoff, request the redirect URL with `&format=json` **once** from the mobile browser. Associate the resulting click ID with the signed-in account through your backend before navigating to the returned store URL. Preserve the original browser platform when proxying and restrict navigation to your own configured store destinations. Send the saved click ID during signed verification after login.

A user without reliable evidence stays unmatched. The SDK never reads the clipboard, requests an advertising identifier or guesses a match from device characteristics.

## Verify the account on your backend

The client sends observations. It cannot authorize payments or rewards. After opening and resolving referral evidence, send `installId` to your own authenticated server. Have that server derive the opaque customer ID from the session and use it consistently with RevenueCat or Superwall. Avoid names and email addresses. Identify on login and signal signup only for a new account.

Your server calls `POST https://api.supermacaw.com/api/mobile/v1/verify` with a signed body. Example test payload with placeholder values follows.

```json
{
  "type": "mobile.verify",
  "programId": "PROGRAM_UUID",
  "publishableKey": "PUBLIC_KEY",
  "installId": "INSTALL_UUID",
  "customerId": "acct_42",
  "signup": true,
  "test": true
}
```

Use `Content-Type: application/json`. Set `x-sm-timestamp` to current Unix seconds and `x-sm-signature` to the hex HMAC-SHA256 of `timestamp.programId.rawBody` with the Custom API key. Sign the exact JSON bytes you send. Keep the key on the server. Re-sign retries without changing identity. Include `clickId` for the account handoff. Only use `verifiedInstall: true` and `installProofId` after your server independently validates installation evidence and enforces replay protection. A client-provided UUID or referrer alone cannot prove an install. Use authenticated provider webhooks for sales, renewals and refunds.

## Test and troubleshoot

1. Set `test: true` in the client and server. Use the dashboard’s test link or reference. Check the matching test indicators. Keep provider test deliveries isolated.
2. Try an unrelated link, an unmatched first open, a matched open, an account handoff, repeated registration and a denied request. Confirm the account from your own backend. Never send live customer records in tests.
3. Confirm that duplicate deliveries cannot create new awards. Check a sandbox purchase, renewal and refund in your provider and SuperMacaw. Test traffic must leave live customers, commissions and revenue unchanged.
4. Verify installed and freshly installed flows on physical devices before publishing. Remove test mode on both sides together.

| Symptom | What to check |
| --- | --- |
| Consent declined | Continue normal app use and stop sending events. Never gate access on permission. |
| No match | Confirm the host, exact app path, platform, key, reference and attribution window. Resolve evidence before signing the account handoff. |
| HTTP 404 | Check mode, key, app store listing and link eligibility. Live tracking requires an active program. |
| HTTP 409 | Check for a missing open or an existing binding. Keep the original ID and resolve the conflicting evidence on the server. |
| HTTP 422 | Check IDs and field formats. Use opaque account IDs with letters, digits, dots, colons, underscores or hyphens, up to 128 characters. |
| HTTP 429 | Back off. Check for listeners mounted more than once. |
| Network error | Transient transport or server failures retry once with the same event ID. No persistent offline queue is used. Retry failed startup after connectivity returns. |

Each accepted receipt includes `installId`, `firstOpen`, `attributed`, optional `clickId` and `verified`. A matched receipt alone does not establish commission eligibility. App-local UUIDs are excluded from backup and scoped to the app key and mode. Reinstalling or clearing app data can create a new ID. Preserve the original account binding on the backend.

## Privacy

For partner advertising measurement, this SDK declares tracking on `api.supermacaw.com` in its iOS privacy manifest. Explain the purpose in `NSUserTrackingUsageDescription` and obtain [App Tracking Transparency authorization](https://developer.apple.com/support/user-privacy-and-data-use/) while the app is active. Without authorization the iOS SDK returns a consent error before posting. The app owns the prompt, consent changes, privacy notices, store disclosures and any other applicable permissions. Never record full URLs, identifiers or headers in support logs.

[SuperMacaw](https://supermacaw.com) · [AI agents](https://supermacaw.com/agents) · [Documentation](https://supermacaw.com/docs) · [Help center](https://supermacaw.com/help) · [Contact](https://supermacaw.com/contact)

[AI integration instructions](llms.txt)

After rollout, see the [Swift guide](https://supermacaw.com/docs/swift), [SDK overview](https://supermacaw.com/docs/mobile-sdks) and [mobile API](https://supermacaw.com/docs/mobile-api).
