# FlagFlipper

> **Community fork:** This repository is a fork of
> [RomashkaTea/ios-flagflipper](https://github.com/RomashkaTea/ios-flagflipper),
> built for the **iPhone 17 (`iPhone18,1`) on iOS 27.2.1** (builds 24B119 and
> 24B156); **untested on other devices**. Includes iOS 27.2.1 Terminus KRW
> reliability fixes and a dedicated **Presets** tab for Solarium/Liquid Glass
> experiments.

FlagFlipper gives you a searchable view of Apple's on-device feature flags. You
can inspect the flags defined by iOS, see which ones have an override, and force
an individual flag on or off without disturbing the rest of its domain.

> [!IMPORTANT]
> FlagFlipper supports DarkSword's range (**iOS/iPadOS 17.0–18.7.1** and
> **26.0–26.0.1** on arm64e iPhones and iPads, excluding A19/A19 Pro and M5
> devices) and adds a Terminus path for **iOS 27.0–27.2.1** (24A/24B builds).
> Terminus validates the running machine/build against its exact-build
> kernelcache and bundled profiles, including a local `iPhone18,1` profile for
> 24B119/24B156. Unsupported layouts fail closed before any kernel write.

This is research software for a device you own and are authorized to test.
Feature flags are private, undocumented, and sometimes unfinished.

> [!WARNING]
> An override can crash an app or system service, and a bad flag
> can leave the device in a boot loop. Make a current backup and **enable Find My
> before changing flags**.
>
> If a looping device can still connect to Wi-Fi or cellular service, a pending
> [remote erase through Find My](https://support.apple.com/guide/iphone/erase-a-device-iph21a030ae3/ios)
> may be received and clear the bad override. This is only a last-chance option,
> not a guaranteed recovery method. It permanently erases all content and
> settings, requires the Apple Account password to reactivate the device, and
> may never reach a device that cannot get online. If it succeeds, it may avoid
> a computer firmware restore—which installs the latest available OS—and give
> you a chance to keep the currently installed iOS/iPadOS version.

## What it does

- Searches flags by name or domain.
- Shows each flag's declared default and development phase, when available.
- Distinguishes inherited values from explicit on/off overrides.
- Lets you **Force On**, **Force Off**, or **Use Default** for one flag at a
  time.
- Lets you **Add Flag** to create an override for a domain/flag that is not
  already in the catalog, with an initial Force On or Force Off value.
- Shows the target and current overrides on the **Presets** tab. **Restore
  appearance** and **Revert** let you review and deselect individual changes
  before returning matching values to system defaults.
- Preserves unrelated flags and metadata in the same plist.

## How it works

iOS keeps the definitions and overrides in different places:

|                    | Path                                                   |
| ------------------ | ------------------------------------------------------ |
| System definitions | `/System/Library/FeatureFlags/Domain/*.plist`          |
| Overrides          | `/private/var/preferences/FeatureFlags/Domain/*.plist` |

FlagFlipper reads the live system definitions and, after access has been
prepared, merges in the override directory by domain and flag name. An
override that no longer appears in a system definition still shows up in the
app, so it can be removed safely. No build-specific flag catalog is bundled;
the list always comes from the installed OS.

Tapping **Prepare Access** selects the backend for the running OS. On iOS 17
through 26, FlagFlipper runs the vendored Lara/DarkSword path, loads the
offsets needed for this build, and escapes the app sandbox. If the offsets are
not already available, FlagFlipper reads the running kernel cache and resolves
them locally. On iOS 27, it initializes the vendored Terminus backend (including
its exact-build kernelcache download, patchfinder, and KASLR resolver), asks
Terminus to issue read-write sandbox extension tokens for `/` and
`/private/var`, tears the kernel session down immediately, and consumes the
tokens. Issued tokens are cached for the current boot so later launches do not
run the kernel exploit again. The app must not be attached to a debugger during
this step.

The Terminus path is a kernel read/write (**KRW**) primitive. FlagFlipper only
uses it for the ownership changes needed to write FeatureFlags plists, and
tears the KRW session down as soon as the write finishes.

### Restoring the iOS 18-style UI

**Presets → Appearance → iOS 18 — Balanced** is a single experimental preset
for devices where *SwiftUI Solarium Only* caused white icons or a transparent
keyboard. It aims to retain some classic notification styling. It cannot
guarantee the full iOS 18 appearance or an opaque keyboard.

- If SwiftUI/Solarium, IconServices/EnhancedGlass or
  IconServices/SolariumCornerRadius is forced off, Balanced clears that
  override. It preserves forced-on values for these three settings.
- It targets the three companion switches listed below with Force Off.
  Other flags, including unrelated changes from Full Off, stay as they are.
- The review screen lists only pending changes. Starting with SwiftUI
  Solarium Only, expect one reset and three overrides. **Revert** can clear
  the companion overrides. It cannot recover previous values or reapply
  the SwiftUI and icon overrides that Balanced removed.

#### Other Solarium tests

The **iOS 18 Style — Core** preset groups four Solarium overrides. A device
booting with these values does not establish that all UI elements render
correctly. Mixed styles can produce white icons, blank Control Center tiles,
missing keyboard backgrounds, and app crashes.

- `SwiftUI/Solarium` — Force Off
- `AppleMediaServices/Solarium` — Force Off
- `CoreCDP/SolariumV2` — Force Off
- `Mail/SolariumSearch` — Force Off

**Liquid Glass — Full Off** adds six more overrides. Applying Core over it
leaves those six changes in place. A preset's **Applied** status means that
its listed overrides match, even if additional settings are active.

The **Presets** search bar filters by title, category, risk, domain, or flag.
When only a flag matches, its list expands automatically.

- **Solarium Tests** also includes *SwiftUI Solarium Only* and *Solarium
  Companion Trio* to isolate the two parts of Core.
- **UI Experiments** includes *iOS 27 Fun Extras*, *Classic Photos UI*, and
  *Notification Morph (CornerPocket)*.
- **Legacy UI** includes *iOS 18 Legacy Extras*, based on the community
  `Global.plist` set.

#### Review appearance changes

With the preset search cleared, **Presets → Restore appearance** shows only
groups with matching overrides. Opening a group does not write anything.

| Group | Changes available for review |
| --- | --- |
| White icons | The two IconServices settings, leaving Core alone. |
| Notification Center | The three companion settings and the CornerPocket animation. SwiftUI stays unchanged. |
| Full Off extras | All six additions to Core, including IconServices and the SpringBoard HUD. |
| Transparent keyboard or missing backgrounds | All matching Solarium overrides in Full Off, including Core. Restoring them may remove the iOS 18 look. |

These groups are troubleshooting options. The catalog has no dedicated
keyboard flag and the app cannot determine the cause of a rendering issue.
An absent group means there are no matching overrides to remove in that group.

**Revert** uses the same review screen for a single preset. Deselect values
you want to keep. **Use System Defaults** clears only the selected matching
overrides. This includes identical values set manually or by overlapping
presets. The app has no record of earlier values. Opposite overrides stay
untouched. Back up the device before making changes.

If a target domain has changed since refresh, the batch stops during staging.
The final file replacements are separate operations. An interruption can
leave a partially applied batch. Review the current values after any error.

#### Test the selection logic

On macOS, the catalog tests run without the app or a connected device.

```sh
swiftc App/FlagCatalog.swift Tests/AppearanceResetTests.swift -o /tmp/appearance-tests
/tmp/appearance-tests
```

### Writing an override

FlagFlipper changes only the selected flag's `Enabled` field. **Use Default**
removes that field instead of writing a guessed value. Any other fields in the
flag—and every other entry in the domain—are left intact.

Writes are guarded against stale data and partial updates. Before replacing a
domain plist, the app checks that it still matches the last refresh, validates
its contents, writes a complete replacement beside it, preserves its mode and
owner, and atomically renames the new file into place. It then syncs the
directory and reads the file back for verification.

The preferences directories only change ownership for the duration of a write.
FlagFlipper saves the original UID and GID in an on-device receipt first. If the
app is interrupted before ownership is restored, it blocks further changes and
offers **Repair Directory Ownership**.

## Build and install

You will need:

- an arm64e iPhone or iPad on iOS/iPadOS 17.0–18.7.1 or 26.0–26.0.1 (excluding
  A19/A19 Pro and M5 devices), or a supported 24A/24B Terminus target on
  iOS/iPadOS 27.0–27.2.1;
- a Mac with an Xcode version that supports iOS 18; and
- an Apple development team, or another appropriate way to sign and install
  the app.

The Xcode project is checked in. Open it directly:

```sh
git clone <repository-url>
cd FlagFlipper
open FlagFlipper.xcodeproj
```

Select the **FlagFlipper** target, choose your team under **Signing &
Capabilities**, and set a bundle identifier available to that team. Keep the
architecture set to `arm64e`, select the physical device, then build and
install.

Once the app is installed, stop the Xcode debugging session and launch it from
the device. **Prepare Access** deliberately refuses to run while a debugger is
attached.

The project is generated from `project.yml`. If you change that file, install
[XcodeGen](https://github.com/yonaskolb/XcodeGen) and regenerate the project:

```sh
xcodegen generate
```

Signing is disabled in the project definition, so you will need to reapply your
local signing settings after regeneration.

## Using the app

1. Open FlagFlipper and tap **Prepare Access**.
2. Wait for **Access ready**.
3. Find a flag by browsing or searching for its name or domain.
4. Open its menu and choose **Force On**, **Force Off**, or **Use Default**.
5. Restart the affected app or service. Some flags do not take effect until the
   device is restarted.

The value shown as **Definition** comes from the system plist. It is not a live
reading of the feature's effective state. **Unspecified** simply means that the
definition has no boolean `Enabled` key. Some Apple components also define
flags entirely in code; those cannot be discovered from the domain plists and
will not appear here.

## Compatibility notes

The compatibility gate mirrors the range published by the
[pinned Lara release](https://github.com/rooootdev/lara/blob/879e3fae0822776d1f75f91d9f2d1aee505f339e/README.md).
Lara describes iOS 16.x as experimental: DarkSword may affect those versions,
but the required offsets are not generally supported. For that reason
FlagFlipper does not enable iOS 16.x. Lara also notes that results can vary on
M-series iPads.

### iOS 27 Terminus notes

- Terminus only admits iOS 27.0–27.2.1 / 24A–24B builds and validates the exact
  machine/build geometry against the downloaded kernelcache. Unlisted or
  unrecognized layouts fail closed before any kernel write.
- The ANE parser bug is fixed in iOS 27.3 beta 1, so iOS 27.3 and later are not
  admitted.
- The first preparation on a build may download its exact kernelcache from
  Apple's firmware CDN and resolve KASLR, which can take a minute.
- Sandbox access uses Terminus's zero-carrier sandbox-token path rather than
  patching live sandbox records, and the Terminus KRW session is deinitialized
  immediately afterwards. Tokens are cached per boot in the app's Documents
  directory.
- Changing a flag that requires directory ownership changes temporarily
  reinitializes Terminus, brackets the APFS ownership operation with an
  acknowledged bulk session where supported, and tears the session down again.
  A same-boot marker left by an interrupted bulk session makes the next attempt
  refuse until reboot.
- The vendored Terminus sources, licenses, and local changes are documented in
  `Vendor/Terminus/VENDORED.md`.

## Fork notes

This fork keeps the original project as `upstream`:

```sh
git remote add upstream https://github.com/RomashkaTea/ios-flagflipper.git
git fetch upstream
```

To publish the fork, create it on GitHub and add your copy as `origin`:

```sh
git remote add origin git@github.com:<your-account>/ios-flagflipper.git
git push -u origin main
```

Changes in this fork include the iOS 27.2.1 Terminus KRW fixes, the **Presets**
tab and batch preset writer, and the preset flag catalog. Upstream FlagFlipper
is by RomashkaTea; all original code and vendored components retain their
licenses below.

## Repository layout

```text
App/                    SwiftUI app, guarded storage layer, and Terminus bridge
Vendor/Lara/            Pinned DarkSword/Lara access sources, headers, libraries
Vendor/Terminus/        Vendored Terminus KRW/KASLR backend and templates
project.yml             XcodeGen project definition
FlagFlipper.xcodeproj/  Generated Xcode project
```

## License

FlagFlipper is available under the [GNU Affero General Public License
v3.0](LICENSE).

The access components in `Vendor/Lara` come from
[rooootdev/lara](https://github.com/rooootdev/lara), pinned to commit
`879e3fae0822776d1f75f91d9f2d1aee505f339e`. They are also distributed under
the AGPL-3.0. See [`Vendor/Lara/README.md`](Vendor/Lara/README.md) for the local
changes and checksums of the bundled libraries.

The iOS 27 access components in `Vendor/Terminus` come from Terminus and the
enhanced Terminus integration in
[34306/FilzaJailed27](https://github.com/34306/FilzaJailed27) (patchfinder,
dynamic profiles, MTE-aware handling, and zero-only sandbox tokens), licensed
under GPL-3.0 with exceptions, together with its MIT-licensed
`libgrabkernel2` and `partial` dependencies. See
[`Vendor/Terminus/VENDORED.md`](Vendor/Terminus/VENDORED.md) and
[`Vendor/Terminus/LICENSE.txt`](Vendor/Terminus/LICENSE.txt).
