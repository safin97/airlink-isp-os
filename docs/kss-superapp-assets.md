# KSS Design 03 artwork

The user-supplied reference is `/Users/safin/Downloads/KSS-Design-03.zip`. Its Home, QR/Wallet, Apps/Sectors and Owner/Account screenshots guided the responsive Flutter components. The screenshots themselves are not shipped as UI.

New illustrations were generated with the built-in **image_gen.imagegen** tool using the [imagegen skill](/Users/safin/.codex/skills/.system/imagegen/SKILL.md). No external image model or copied commercial illustration was used. Existing AirLink logo assets remain in place.

| Workspace asset | Prompt description and use |
| --- | --- |
| `frontend/assets/kss/kurdistan-hero.png` | Panoramic premium telecommunications/super-app background: Kurdistan mountains, historic stone bridge, sandstone citadel and city at blue hour; royal blue/navy atmosphere, clear upper-left negative space; no lettering or logos. This is an artistic landscape composite, not a documentary view of one place. Used behind real localized header components. |
| `frontend/assets/kss/service-atlas.png` | Consistent polished 3D app illustrations, 4 columns × 3 rows: taxi, bus, delivery scooter, aircraft; hotel, Wi-Fi router, grocery basket, pharmacy; food, briefcase, wallet, app cubes. Rounded forms, royal blue/yellow accents, soft shadows, transparent background requested. The returned artwork includes soft light tiles. Each cell is clipped by Flutter; icons are not recreated as text or emoji. |
| `frontend/assets/kss/transport-promo.png` | Wide 3:1 premium airport/city-services advertising background, realistic yellow taxi and blue coach on the right, airplane overhead, blue-hour Kurdistan landscape, navy negative space on the left; no words/logos. The headline, body text, navigation and carousel remain live Flutter widgets. |

Original generated files are preserved in `/Users/safin/.codex/generated_images/01a2a9f2-19cf-77f0-a455-9b2341dc404f/`:

- Hero: `exec-28e12858-2089-4a16-9fd6-f312deff53d1.png`
- Icon atlas: `exec-624d62fb-f81b-4254-93eb-74b2363e9c3f.png`
- Promotion: `exec-1fe283e7-27a4-420c-bf52-b5a56419f3b5.png`

The KSS wordmark, yellow accent and Kurdistan flag are responsive Flutter text/custom-paint components. Dynamic uploaded icons and covers use the existing owner-authorized image storage API. New artwork files were copied without overwriting their originals.
