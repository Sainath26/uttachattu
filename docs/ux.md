# Scanner experience · Android first

Use the [basic still](../context/designs/basic.png) for spacing and information hierarchy, the [advanced still](../context/designs/advanced.png) for panel proportions and the [storyboard](../context/designs/flow.jpg) for transitions. Do not reproduce the simulated system clock, fictional product data, score or recommendations.

## Screen sequence

| State | Show | Interaction and recovery |
| --- | --- | --- |
| Entry | Bottom-aligned rounded panel with visible surroundings where supported, large close control and a compact language selector using native names | Use the phone locale if supported. Otherwise present the language picker. Keep the choice for the next scan. |
| Permission | Localized explanation of camera use | Ask for camera only. If denied, offer permission settings or close. No microphone prompt. |
| Viewfinder | Live local preview, framing guides, shutter and torch where available | Ask for the ingredients or nutrition panel. Allow a closer crop. No continuous upload or automatic capture. |
| Before upload | Actual crop, current recipient, purpose, data retention and linked details | Offer send, retake or cancel. Remember consent only for the current policy and data types. No request carrying the crop before acceptance. |
| Reading | Thumbnail, selected language, progress stage and cancel | Keep the panel responsive. After five seconds show a waiting message. Never fabricate a percentage. |
| Result | Ingredient summary, allergen wording and readable nutrition with the basis beside the figures | Switch portion, open original English, tap a term for explanation, add the other panel, switch language or listen. Show no score. |
| Partial | Keep readable sections, mark the obscured area and name what to capture next | Offer retake or add panel. If sources conflict, show both with their original wording. Require selection or leave unknown. |
| Playback | Selected section, language, stop and replay | Only on explicit action. Stop on close, new scan, changed portion or language. Hide unsupported audio controls. A failed voice request leaves the text intact. |
| Exit | Previous app or system context where permitted | Close or Android Back from the root cancels capture, pending work and playback. Back from a detail returns to the card. Do not reopen for a late response. |

## Tamil example copy for review

| Purpose | Draft |
| --- | --- |
| Capture | உணவுப் பொட்டலத்தில் உள்ள விவரங்களைப் படம் எடுக்கவும் |
| Cloud OCR | படத்தில் நீங்கள் தேர்ந்தெடுத்த பகுதி, அதிலுள்ள எழுத்துகளைப் படிக்க Sarvam Document AI சேவைக்கு அனுப்பப்படும். இந்தச் சேவை படத்தையும் முடிவுகளையும் வழக்கமாக 45 நாட்கள் வைத்திருக்கும். |
| Actions | அனுப்பு · மீண்டும் படம் எடு · ரத்து செய் |
| Slow scan | இன்னும் படித்துக் கொண்டிருக்கிறோம். சிறிது நேரம் காத்திருக்கவும். |
| Unclear header | அளவு தெளிவாகத் தெரியவில்லை. அட்டவணையின் தலைப்பையும் சேர்த்துப் படம் எடுக்கவும். |
| Printed and calculated values for A2 | 100 மி.லிக்கு மொத்த சர்க்கரை 6 கிராம் · முழு பாட்டிலில் (250 மி.லி.) 15 கிராம் |
| Detail and speech | அசல் ஆங்கிலம் · கேட்க · நிறுத்து · மீண்டும் கேட்க |

Use current server-provided disclosure details. The Tamil example covers only the proposed image route. Identify text and optional audio processors separately.

## Visual checks

Keep the result in the lower panel with a stable close control. Let content scroll vertically rather than clipping long ingredient lists. Provide an opaque, high-contrast fallback, screen-reader labels, at least 48 logical pixels for touch targets and reduced motion. Test 200% text scaling, bright and dark backgrounds, long Tamil labels and Urdu directionality with Latin codes and decimal units. Do not rely on color alone. Show the unit and basis at every text size.
