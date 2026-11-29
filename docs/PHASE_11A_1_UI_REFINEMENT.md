# Phase 11A.1 UI refinement

The official Flutter handoff supplies the GistKora logo, app icon, peach background, welcome couple photograph and skyline. The reference poster supplies the hierarchy of the featured gist, connected trail, community tabs, profile details and private conversation. The welcome photograph appears on welcome. The skyline is used as an illustrated community cover. The disabled sign-in button uses the multicolor mark from [Google's official sign-in assets](https://developers.google.com/identity/branding-guidelines).

## Assets to supply

| Asset | Requested delivery | Placement |
| --- | --- | --- |
| Separate portraits for Amina, Aisha, Tobi and Chisom | One approved JPEG/WebP per person, minimum 720 × 900, portrait crop with the face in the center safe area and room for circular crops. Include subject consent or source rights for preview and release. | Profiles, discovery, dating, feed avatars and inbox |
| Featured gist photograph or illustration | Landscape JPEG/WebP, minimum 1200 × 750, subject positioned on the right with a quiet left third for the heading | Home featured gist |
| Campus Gist cover | Approved landscape JPEG/WebP, minimum 1200 × 630 with a centered landmark and crop-safe edges | Community cover |
| Reference decorative artwork | Transparent SVG or PNG exports for the hearts, trail graphics and any custom icon shapes | Home and Gist Trail |
| Brand typeface, if applicable | Family, weights, font files and app embedding license | Global typography |

Preview identity cards use individual colors, initials and native illustration. Fixture identities live in one catalog so links, avatars, names and chat eligibility remain consistent. Aisha has the accepted connection in the sample scenario. Tobi and Chisom can receive a local sample request. Dating interactions model separate opt-in and verification states. The voice-note waveform models presentation only.

The router registers fixture routes only for debug builds with the explicit preview option enabled. Preview widgets do not call feature APIs. Configuration and session handling continue through the existing Riverpod, GoRouter, Dio and secure storage implementation.

[Phase 11A captures](../artifacts/android-phase-11a/screen-overview.png)

## Verification

Flutter analysis completed with no issues. The default suite passed six tests and skipped three preview-only cases. A run with the preview flag enabled passed all four preview tests, including the simulated keyboard inset at a 320-pixel logical width.

The Android debug build ran on a Galaxy S21. The physical device displayed the keyboard, and the composer and attachment and microphone actions stayed visible above it. Screenshots include each main refined screen and the dating eligibility and opt-in states. The earlier Pixel 6a emulator stalled during its package update, so the updated captures are from the Galaxy S21.

The x64 release APK was compiled with the preview flag supplied. A comparison of its compiled snapshot to the debug snapshot found the preview route marker, fixture name, and preview banner only in the debug package. The standard sign-in label appeared in both.

[Updated captures](../artifacts/android-phase-11a-1/screen-overview.png) · [Before and after](../artifacts/android-phase-11a-1/before-after.png) · [Galaxy S21 software keyboard](../artifacts/android-phase-11a-1/15-software-keyboard.png)
