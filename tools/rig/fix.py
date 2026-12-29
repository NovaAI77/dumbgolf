"""Clean up Meshy auto-rig skin weights without touching the skeleton.
Reads the arrays dumped from Godot, writes bones/weights back in the same vertex order."""
import json, sys
import numpy as np
import scipy.sparse as sp
from scipy.sparse.csgraph import dijkstra

D = sys.argv[1] if len(sys.argv) > 1 else '/tmp/rigdata/'
info = json.load(open(D + 'info.json'))
V = np.fromfile(D + 'verts.bin', dtype=np.float32).reshape(-1, 3).astype(np.float64) * 100.0   # metres, Z up
F = np.fromfile(D + 'idx.bin', dtype=np.int32).reshape(-1, 3)
B = np.fromfile(D + 'bones.bin', dtype=np.int32).reshape(-1, 4)
Wt = np.fromfile(D + 'weights.bin', dtype=np.float32).reshape(-1, 4).astype(np.float64)
names = [b[0].replace('mixamorig_', '') for b in info['binds']]
bone_names = [b.replace('mixamorig_', '') for b in info['bones']]
rest = {n: np.array(r) * 100.0 for n, r in zip(bone_names, info['rest'])}
nb = len(names)
idx = {n: i for i, n in enumerate(names)}
n = len(V)

W = np.zeros((n, nb))
np.add.at(W, (np.repeat(np.arange(n), 4), B.ravel()), Wt.ravel())
W /= W.sum(1, keepdims=True)

# weld split vertices (UV seams) so the surface graph is connected
key = np.round(V * 2e4).astype(np.int64)
_, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
inv = inv.ravel()
m = len(first)
P = V[first]
Ww = np.zeros((m, nb)); cnt = np.zeros(m)
np.add.at(Ww, inv, W); np.add.at(cnt, inv, 1)
Ww /= cnt[:, None]
Fw = inv[F]
E = np.vstack([Fw[:, [0, 1]], Fw[:, [1, 2]], Fw[:, [2, 0]]])
E = E[E[:, 0] != E[:, 1]]
E = np.unique(np.sort(E, 1), axis=0)
L = np.linalg.norm(P[E[:, 0]] - P[E[:, 1]], axis=1)
G = sp.coo_matrix((L, (E[:, 0], E[:, 1])), shape=(m, m)).tocsr()
G = G + G.T
ncomp, lab = sp.csgraph.connected_components(G, directed=False)
print('verts', n, 'welded', m, 'edges', len(E), 'mean edge mm', L.mean() * 1000, 'components', ncomp, np.sort(np.bincount(lab))[::-1][:6])

def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def geo(seeds):
    d = dijkstra(G, directed=False, indices=np.flatnonzero(seeds), min_only=True)
    return d

def near(joint, r):
    return np.linalg.norm(P - rest[joint], axis=1) < r

orig = Ww.copy()
mask = np.ones((m, nb))
FING = ('Index', 'Middle', 'Ring', 'Pinky', 'Thumb')
TORSO = ['Hips', 'Spine', 'LeftUpLeg', 'RightUpLeg', 'LeftLeg', 'RightLeg', 'LeftFoot', 'RightFoot', 'LeftToeBase', 'RightToeBase', 'Head', 'headfront']
UPPER = ['Spine1', 'Spine2', 'Neck']
report = {}
for S, O in (('Left', 'Right'), ('Right', 'Left')):
    fingers = [i for i, nm in enumerate(names) if nm.startswith(S + 'Hand') and any(f in nm for f in FING)]
    lower = fingers + [idx[S + 'Hand'], idx[S + 'ForeArm']]
    seeds = Ww[:, fingers].sum(1) > 0.6
    d = geo(seeds)
    dE = np.median(d[near(S + 'ForeArm', 0.07) & np.isfinite(d)])
    dS = np.median(d[near(S + 'Arm', 0.10) & np.isfinite(d)])
    dW = np.median(d[near(S + 'Hand', 0.05) & np.isfinite(d)])
    print(S, 'arm geodesic: wrist %.3f elbow %.3f shoulder %.3f  seeds %d' % (dW, dE, dS, seeds.sum()))
    d = np.where(np.isfinite(d), d, 9.0)
    for b in lower:
        mask[:, b] *= 1 - ss(dE + 0.09, dE + 0.17, d)
    mask[:, idx[S + 'Arm']] *= 1 - ss(dS + 0.14, dS + 0.36, d)
    # hand/finger bones stay below the forearm
    for b in fingers + [idx[S + 'Hand']]:
        mask[:, b] *= 1 - ss(dW + 0.07, dW + 0.14, d)
    opp = [i for i, nm in enumerate(names) if nm.startswith(O) and ('Arm' in nm or 'Hand' in nm or 'Shoulder' in nm)]
    for b in [idx[t] for t in TORSO] + opp:
        mask[:, b] *= ss(dS - 0.16, dS - 0.04, d)
    for b in [idx[t] for t in UPPER]:
        mask[:, b] *= ss(dS - 0.20, dS + 0.04, d)
    mask[:, idx[S + 'Shoulder']] *= ss(dS - 0.24, dS - 0.12, d)
    mask[:, idx[S + 'Arm']] *= ss(dE - 0.16, dE - 0.06, d)      # upper-arm bone off the wrist/hand
    # legs: nothing from the other side of the body
    sgn = 1.0 if S == 'Left' else -1.0
    for t in ('UpLeg', 'Leg', 'Foot', 'ToeBase'):
        mask[:, idx[S + t]] *= ss(-0.012, 0.012, sgn * P[:, 0])
    # shins/feet don't reach up into the pelvis, thighs don't reach the feet
    kz = rest[S + 'Leg'][2]
    for t in ('Foot', 'ToeBase'):
        mask[:, idx[S + t]] *= 1 - ss(kz * 0.55, kz * 0.8, P[:, 2])
    mask[:, idx[S + 'Leg']] *= 1 - ss(kz + 0.14, kz + 0.26, P[:, 2])
    mask[:, idx[S + 'UpLeg']] *= ss(kz * 0.35, kz * 0.7, P[:, 2])
# head: only head/neck bones above the jaw line
hz = rest['Head'][2]
for i, nm in enumerate(names):
    if nm in ('Head', 'headfront', 'Neck'):
        continue
    if nm in ('Spine2', 'LeftShoulder', 'RightShoulder'):
        mask[:, i] *= 1 - ss(hz - 0.03, hz + 0.05, P[:, 2])
    else:
        mask[:, i] *= 1 - ss(hz - 0.13, hz - 0.05, P[:, 2])
# hips/spine bones stay off the lower legs
kz = rest['LeftLeg'][2]
for t in ('Hips', 'Spine', 'Spine1', 'Spine2'):
    mask[:, idx[t]] *= ss(kz - 0.05, kz + 0.12, P[:, 2])

removed = (orig * (1 - mask))
print('weight mass removed per bone (vertex-equivalents), top:')
tot = removed.sum(0)
for i in np.argsort(-tot)[:16]:
    print('   %-22s %8.1f  (verts with >0.05 removed: %d)' % (names[i], tot[i], (removed[:, i] > 0.05).sum()))
print('verts losing >20%% of their weight: %d of %d' % ((removed.sum(1) > 0.2).sum(), m))

def normalise(A, fallback):
    s = A.sum(1)
    bad = s < 1e-3
    A[bad] = fallback[bad]
    return A / A.sum(1, keepdims=True), int(bad.sum())

Ww, bad = normalise(orig * mask, orig)
print('verts left with no weight after masking (kept original):', bad)

# smooth along the surface so joints bend over a wider band, then re-mask
deg = np.asarray((G > 0).sum(1)).ravel()
A = sp.diags(1.0 / np.maximum(deg, 1)) @ (G > 0).astype(np.float64)
ITER = int(sys.argv[2]) if len(sys.argv) > 2 else 60
for it in range(ITER):
    Ww = 0.5 * Ww + 0.5 * (A @ Ww)
# fingers keep their original crispness
fing = [i for i, nm in enumerate(names) if any(f in nm for f in FING)]
fz = orig[:, fing].sum(1) > 0.5
Ww[fz] = (orig * mask)[fz]
Ww, bad2 = normalise(Ww * mask, orig)

# top-4 influences per vertex
order = np.argsort(-Ww, axis=1)[:, :4]
top = np.take_along_axis(Ww, order, 1)
top[top < 0.004] = 0
top /= top.sum(1, keepdims=True)
change = np.abs(Ww - orig).sum(1) / 2
print('mean weight change per vertex %.3f, verts changed >10%%: %d, >30%%: %d' % (change.mean(), (change > 0.1).sum(), (change > 0.3).sum()))
outB = order[inv].astype(np.int32)
outW = top[inv].astype(np.float32)
outB[outW == 0] = 0
outB.tofile(D + 'bones_new.bin'); outW.tofile(D + 'weights_new.bin')
np.save(D + 'change.npy', change[inv])
print('written')
