"""Robot golfer: make the dome (everything above the waist seam, plus arms and head) one rigid turret
so it can spin on the legs without twisting the mesh. Skeleton untouched."""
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
r = np.hypot(V[:, 0], V[:, 1])
top = (V[:, 2] > SEAM) | ((r > 0.49) & (V[:, 2] > 0.45))
N = np.zeros_like(W)
# top: arms and head keep their own bones, everything else rides the spinning spine bone
keep = arm + head
N[np.ix_(top, keep)] = W[np.ix_(top, keep)]
N[top, idx['Spine2']] = 1.0 - N[top].sum(1)
# shoulders are bolted to the dome
for s in ('LeftShoulder', 'RightShoulder'):
    N[:, idx['Spine2']] += N[:, idx[s]]; N[:, idx[s]] = 0
bot = ~top
N[np.ix_(bot, leg)] = W[np.ix_(bot, leg)]
N[bot, idx['Hips']] = 1.0 - N[bot].sum(1)
N = np.clip(N, 0, None)
order = np.argsort(-N, axis=1)[:, :4]
w = np.take_along_axis(N, order, 1)
w[w < 0.004] = 0
w /= w.sum(1, keepdims=True)
order[w == 0] = 0
order.astype(np.int32).tofile(D + 'bones_new.bin'); w.astype(np.float32).tofile(D + 'weights_new.bin')
print('top verts', int(top.sum()), 'bottom', int(bot.sum()))
