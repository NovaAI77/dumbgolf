"""Robot golfer re-skin, skeleton untouched:
  legs + hip joints -> leg bones / Hips (stay planted)
  teal bowl          -> Spine  (tilts toward the ball while aiming)
  white dome, arms, head -> Spine2 + arm/head bones (spins on the bowl)"""
import json, sys
import numpy as np
D = sys.argv[1]
SEAM = float(sys.argv[2]) if len(sys.argv) > 2 else 1.075
info = json.load(open(D + 'info.json'))
V = np.fromfile(D + 'verts.bin', dtype=np.float32).reshape(-1, 3).astype(np.float64) * 100.0   # metres, Z up
B = np.fromfile(D + 'bones.bin', dtype=np.int32).reshape(-1, 4)
Wt = np.fromfile(D + 'weights.bin', dtype=np.float32).reshape(-1, 4).astype(np.float64)
names = [b[0].replace('mixamorig_', '') for b in info['binds']]
idx = {n: i for i, n in enumerate(names)}
n, nb = len(V), len(names)
W = np.zeros((n, nb))
np.add.at(W, (np.repeat(np.arange(n), 4), B.ravel()), Wt.ravel())
W /= W.sum(1, keepdims=True)
arm = [i for i, nm in enumerate(names) if any(k in nm for k in ('Shoulder', 'Arm', 'Hand'))]
head = [i for i, nm in enumerate(names) if nm in ('Neck', 'Head', 'headfront', 'HeadTop_End')]
leg = [i for i, nm in enumerate(names) if any(k in nm for k in ('UpLeg', 'Leg', 'Foot', 'Toe'))]
legw = W[:, leg].sum(1)
armw = W[:, arm + head].sum(1)
z = V[:, 2]
r = np.hypot(V[:, 0], V[:, 1] + 0.03)
top = ((z > SEAM) | ((armw > 0.5) & (z > 0.45))) & ~((legw > 0.6) & (z < 0.9))
bowl = ~top & (z > 0.79) & ~((legw > 0.5) & (r > 0.2) & (z < 0.95))
legs = ~top & ~bowl
for nm, m in (('top', top), ('bowl', bowl), ('legs', legs)):
    print(nm, int(m.sum()), 'z %.2f..%.2f' % (z[m].min(), z[m].max()))
N = np.zeros_like(W)
keep = arm + head
N[np.ix_(top, keep)] = W[np.ix_(top, keep)]
N[top, idx['Spine2']] = 1.0 - N[top].sum(1)
for s in ('LeftShoulder', 'RightShoulder'):
    N[:, idx['Spine2']] += N[:, idx[s]]; N[:, idx[s]] = 0
N[bowl, idx['Spine']] = 1.0
N[np.ix_(legs, leg)] = W[np.ix_(legs, leg)]
N[legs, idx['Hips']] = 1.0 - N[legs].sum(1)
N = np.clip(N, 0, None)
order = np.argsort(-N, axis=1)[:, :4]
w = np.take_along_axis(N, order, 1)
w[w < 0.004] = 0
w /= w.sum(1, keepdims=True)
order[w == 0] = 0
order.astype(np.int32).tofile(D + 'bones_new.bin'); w.astype(np.float32).tofile(D + 'weights_new.bin')
