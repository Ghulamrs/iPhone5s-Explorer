# Morning Walk

A location tracker that draws your walk on a Google map, built to run on an
**iPhone 5s (iPhone6,2) on iOS 12.5.8** — the last release that hardware can
take. Bundle id `PQR.Explorer`, product name *Morning Walk*.

The unusual thing about this repository is not the app. It is that a 2013
phone, running an OS Apple stopped supporting years ago, is still fed by a
current toolchain. Most of what follows exists to keep that true.

## The two branches

| Branch | What it holds |
|---|---|
| `main` | The 2025 tracker sources, ported down onto iOS 12. This is what runs on the phone. |
| `ios12-revival` | The original 2021 app, revived and working. Kept as an archive. |

`ios12-revival` is **not** a feature branch waiting to land — do not merge it.
It is a different version of the application, preserved because it also works.
To put it back on the phone, check it out and run the build script.

The 2021 app talked to a backend that no longer exists and offered a *Groups*
menu that no longer means anything, which is why `main` moved on from it. Its
`TableView*.swift` files were `extension MapViewController`, not independent
screens, so they could not be carried over piecemeal.

## What you need

- **Xcode 26.6** or thereabouts. No legacy Xcode is required — see below.
- **libimobiledevice**, which is what actually talks to the phone:

```bash
brew install ideviceinstaller libimobiledevice
```

- An Apple Developer membership, with the 5s registered to it.

## Setting up

The Google Maps key is a billable credential and this repository is public, so
it is never committed. Create your own copy of the config:

```bash
cp Config.xcconfig.example Config.xcconfig
```

Then put your key in it. It must be authorised in the Google Cloud console for
the bundle id `PQR.Explorer` — a key restricted to some *other* bundle id will
build and install perfectly happily and then render a blank map, with no error
anywhere to explain it.

`Config.xcconfig` is git-ignored. Keep it that way. The key reaches the app as
the build setting `$(GOOGLE_MAPS_API_KEY)`, substituted into `Info.plist` as
`GoogleMapsAPIKey` and read back out of the bundle at launch.

## Building and installing

```bash
./build-and-install.sh
```

That builds, signs, packages and installs in one step. Override the target with
`UDID=... ./build-and-install.sh` for a different device.

## Why the install does not go through Xcode

Xcode 26 **builds** for iOS 12 without complaint: the current iPhoneOS SDK still
declares `MinimumDeploymentTarget = 12.0`, the Swift back-deployment dylibs for
iOS 12 are still shipped, and the compiler still accepts the old language modes.
Support ended; capability did not.

What Xcode genuinely lost is the ability to *talk* to such a device. It carries
developer disk images only back to iOS 15, so an iOS 12 phone does not appear in
`xctrace` or `devicectl` at all. libimobiledevice reimplements Apple's wire
protocols from outside and sees the phone immediately, which is why the install
goes through `ideviceinstaller` instead.

Note that `ideviceinstaller` 1.2.0 takes a subcommand, not a flag:
`ideviceinstaller -u UDID install foo.ipa`.

This all works only because the iPhone 5s is **arm64** — it was Apple's first
64-bit phone. Modern toolchains can no longer emit 32-bit ARM, so an iPhone 5
could not be targeted this way at all.

## Debugging

There is no developer disk image for 12.5.8, so there is no debugger, no
breakpoints and no `idevicescreenshot`. The one window into a running app is the
system log:

```bash
idevicesyslog -u <UDID> > /tmp/syslog.txt
```

Start it, launch the app by hand, then read. It is more useful than it sounds.
Storyboard string lookups (`result: <text>`) reveal which screen is on display,
`GMSCore` strings prove a map really instantiated, and UIKit states genuine
faults in plain English — a black screen here was diagnosed by the line
*"The app delegate must implement the window property"*.

## Editing the sources

The deployment target is the guardrail: at `IPHONEOS_DEPLOYMENT_TARGET = 12.0`
the compiler **refuses** anything newer than iOS 12 rather than letting it reach
the device and crash. Port features boldly — if it compiles, the 5s can run it.

When it does object, the pattern already in the sources is:

```swift
if #available(iOS 13.4, *) { /* the new way */ } else { /* what 12.5 can do */ }
```

Three things that are easy to break:

- **GoogleMaps here is 3.8.0, not 10.x.** The newer SDK requires iOS 15 and can
  never ship to this phone. Code copied from a modern project may need
  translating back — `GMSMapViewOptions` became
  `GMSMapView.map(withFrame:camera:)`, and other calls may need the same.
- **Do not reintroduce `SceneDelegate`** or a `UIApplicationSceneManifest`. The
  scene lifecycle is iOS 13; this app runs the classic delegate-and-window path.
- **Do not remove `var window: UIWindow?`** from `AppDelegate`. Without it UIKit
  will not install the main storyboard and the screen comes up black.

Already handled for iOS 12: `courseAccuracy` and its initialiser (13.4),
`CLLocationManager.authorizationStatus` (14), and `systemGreen`/`systemTeal`
(13), which are written out as the literals they stand for.

## Keeping this buildable, without help

**Nothing old is involved.** No old Mac, no old Xcode, no virtual machine. This is
built with the current macOS and the current Xcode, the same ones you use for any
other app. Three things make it reach a 2013 phone, and none of them is a legacy tool:

1. `IPHONEOS_DEPLOYMENT_TARGET = 12.0` — one build setting.
2. GoogleMaps **3.8.0**, checked into `Pods/` so nothing has to be resolved.
3. The install goes through `ideviceinstaller`, because Xcode cannot see an iOS 12
   device. That is the only step that differs from normal work.

### Day to day

Open `Explorer.xcworkspace` in Xcode and work normally. Editing, building (⌘B),
warnings, jump-to-definition, refactoring — all of it behaves as usual, and the base
configuration carries the Maps key so a GUI build is complete.

The single difference: **⌘R will not run it on the phone.** Xcode has no developer
disk image for iOS 12, so the device does not appear. Use this instead:

```bash
./build-and-install.sh
```

That is the whole workflow. Edit in Xcode, install with the script.

### The compiler is your guardrail

At a 12.0 deployment target Xcode **refuses to build** anything newer than iOS 12
rather than letting it reach the phone and crash. So port features from the modern app
freely: if it compiles, the 5s can run it. When it objects, wrap the call:

```swift
if #available(iOS 13.4, *) { /* the new way */ } else { /* what 12.5 can do */ }
```

### What will eventually break, and what to do about it

**The one real cliff is Xcode raising its minimum deployment target.** Today the SDK
still allows 12.0. One day an Xcode release will not, and that is the moment this stops
building. Check before every Xcode upgrade:

```bash
plutil -p $(xcrun --sdk iphoneos --show-sdk-path)/SDKSettings.plist | grep MinimumDeploymentTarget
```

While that prints `12.0` you are fine. **If a new Xcode raises it, do not delete the
old one** — keep the working `Xcode.app` (rename it, e.g. `Xcode-26.app`) and point at
it when building this project:

```bash
sudo xcode-select -s /Applications/Xcode-26.app/Contents/Developer
```

An archived Xcode that still targets iOS 12 is the whole insurance policy. It costs
disk space and nothing else.

**Xcode 27 reached that cliff** (its SDK says 15.0) and no Xcode 26 was kept, so
`./build-and-install-xcode27.sh` builds with Xcode 27 alone: it gives the build system
15.0 to pass its check, compiles and links for 12.0, rebuilds the storyboards, asset
catalog and CocoaPods stub framework for 12.0, checks that every binary in the app says
12.0, and signs with a valid local profile for `PQR.Explorer` that lists the phone.
`NO_INSTALL=1` stops before the phone. Measured with Xcode 27.0 and 27.3.

If `ideviceinstaller` says *Invalid HostID* or *user denied the trust dialog*, the
phone no longer trusts this Mac: `idevicepair pair` with the phone unlocked, and tap
Trust. Do not run `idevicepair unpair` - it makes the phone forget the Mac as well.

**Two smaller ones.** The provisioning profile expires and must be regenerated — just
re-run the script, which does it, while the Apple Developer membership is current. And
`ideviceinstaller` comes from Homebrew, so `brew upgrade` keeps it working with the
phone.

**None of this affects the iPhone 11 app.** That is ordinary modern development against
the current SDK, unchanged.

## Two traps worth knowing

**Build outside the checkout.** macOS stamps the repository with a
`com.apple.provenance` extended attribute, it propagates into any build
directory created inside it, and `codesign` then fails with *"resource fork,
Finder information, or similar detritus not allowed"*. The build script puts
derived data under `$TMPDIR` for exactly this reason.

**The provisioning profile expires 2026-10-28.** A development-signed app stops
launching once that passes — the app is not broken, iOS simply stops trusting
it. Re-running the build script regenerates the profile and fixes it, but only
while the Apple Developer membership is current. That membership is the one
dependency here with no way around it.
