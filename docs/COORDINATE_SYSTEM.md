# PATHLUME 3D Coordinate Systems & Alignment Mathematics

This document specifies the exact coordinate frame conventions and transformation mathematics used in PATHLUME.

## Coordinate Frames

### 1. FLOOR SPACE
- Right-handed 3D Cartesian system established during floor registration.
- **Scale**: $1 \text{ unit} = 1.0 \text{ meter}$.
- This is the ARCore world space of the mapping session, so its origin and horizontal direction are arbitrary. The start pose (position and camera rotation) is stored as `Floor.origin`.
- Nodes are recorded at phone height. Routing and progress use horizontal distances only.
- **Axes**:
  - $+Y$: Up, aligned with gravity
  - $+X$, $+Z$: Horizontal

### 2. ARCORE WORLD SPACE
- Right-handed 3D coordinate system initialized by Android ARCore when camera tracking begins.
- **Origin $(0,0,0)$**: Camera position at the exact moment ARCore session initializes.
- **Axes**:
  - $+X$: Right relative to camera at startup
  - $+Y$: Up aligned with gravity vector
  - $+Z$: Backward relative to camera at startup (the camera looks along $-Z$)

## Spatial Alignment Mathematics

The rigid 3D transformation $T = (t, R)$ consists of a 3D translation vector $t \in \mathbb{R}^3$ and a rotation quaternion $R \in \mathbb{H}$.

Both spaces are aligned with gravity, so $R$ is a rotation about the vertical axis only. The mapper and the visitor face the same poster, therefore:

$$R = R_y(\text{heading}_{\text{visitor}} - \text{heading}_{\text{origin}}), \qquad t = \mathbf{p}_{\text{visitor}} - R \cdot \mathbf{p}_{\text{origin}}$$

The heading comes from the camera's viewing direction. It is rejected when the phone points steeply up or down.

The native renderer ignores route heights and draws on the floor plane detected by ARCore. Until one is found it assumes the floor is 1.35 m below the phone.

### Forward Transformation ($Floor \rightarrow ARWorld$)
$$\mathbf{p}_{\text{AR}} = T(\mathbf{p}_{\text{floor}}) = R \cdot \mathbf{p}_{\text{floor}} + t$$

```dart
Vector3D transformFloorToAR(Vector3D floorPoint)
```

### Inverse Transformation ($ARWorld \rightarrow Floor$)
$$\mathbf{p}_{\text{floor}} = T^{-1}(\mathbf{p}_{\text{AR}}) = R^{-1} \cdot (\mathbf{p}_{\text{AR}} - t)$$

```dart
Vector3D transformARToFloor(Vector3D arPoint)
```

Both functions are fully implemented in [coordinate_transform.dart](../lib/models/coordinate_transform.dart).
