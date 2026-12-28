# PATHLUME Localization & Alignment Specification

This document details the QR spatial localization pipeline, tracking states, confidence scoring, and relocalization architecture.

## Localization Pipeline

```text
Floor QR Scan
    ↓
Payload Validation (buildingId, floorId, originId)
    ↓
Load Registered Floor Origin
    ↓
Initialize ARCore 6DoF Camera Tracking
    ↓
Visitor faces the start poster and confirms
    ↓
Compute Heading-Only Coordinate Transform (T)
    ↓
Continuous ARCore Pose Stream → Inverse Transform T⁻¹ → Current User Floor Position
```

The QR code tells the app *which* poster was scanned, not where the phone is. The app never assumes a position: it waits for the visitor to confirm.

If tracking is interrupted the state becomes `LOST` and returns to `TRACKING` by itself when ARCore recovers. If the arrows no longer match the building, the visitor returns to the start poster and uses **Line up again**.

## Localization Confidence Matrix

| Confidence Level | Criteria / Signals | Action / State |
| :--- | :--- | :--- |
| **HIGH** | ARCore tracking active, QR localized $< 5$ min ago, distance $< 50$ m | Normal navigation tracking |
| **MEDIUM** | ARCore tracking active, duration $5-15$ min or distance $50-200$ m | Tracking active with mild drift alert |
| **LOW** | ARCore tracking active, duration $> 15$ min or distance $> 200$ m | Recommend relocalization |
| **UNKNOWN** | ARCore tracking stopped, paused, or error | `LOST` state; recovers automatically |

## Physical QR Placement Contract

1. **Location**: Place the floor QR code flat on a wall at eye level, where the mapper faced when adding the start node. Do not put it on the floor: the phone must be upright to give a direction.
2. **Visibility**: Keep unobstructed, clean, well-illuminated.
3. **Orientation**: Fixed physical orientation aligned with registration reference.
