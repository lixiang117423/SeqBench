import { AlignmentResult, DistanceModel, PhyloNode, TreeMethod, isNucleic, uid } from "./models";

// 确定性伪随机数（Mulberry32）用于可复现 Bootstrap
function createRNG(seed = 42): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function leafCount(node: PhyloNode): number {
  if (node.children.length === 0) return 1;
  return node.children.reduce((acc, c) => acc + leafCount(c), 0);
}

export function leafNames(node: PhyloNode): string[] {
  if (node.children.length === 0) return [node.name];
  return node.children.flatMap(leafNames);
}

export function totalBranchLength(node: PhyloNode): number {
  return (node.branchLength ?? 0) + node.children.reduce((acc, c) => acc + totalBranchLength(c), 0);
}

export function renameLeaves(node: PhyloNode, map: Record<string, string>): PhyloNode {
  if (node.children.length === 0) {
    return { ...node, name: map[node.name] ?? node.name };
  }
  return { ...node, children: node.children.map((c) => renameLeaves(c, map)) };
}

// MARK: - 6 种进化距离模型

function pairwiseDistance(a: string, b: string, columns: number[], model: DistanceModel): number {
  let valid = 0, diffs = 0, transitions = 0, purineTs = 0, pyrimidineTs = 0, transversions = 0;
  let cA = 0, cC = 0, cG = 0, cT = 0;

  for (const col of columns) {
    const ca = a[col] ?? "-";
    const cb = b[col] ?? "-";
    if (ca === "-" || cb === "-" || ca === "N" || cb === "N" || ca === "X" || cb === "X") continue;
    valid++;
    if (model === "tamuraNei") {
      const na = ca === "U" ? "T" : ca;
      const nb = cb === "U" ? "T" : cb;
      if (na === "A") cA++; else if (na === "C") cC++; else if (na === "G") cG++; else if (na === "T") cT++;
      if (nb === "A") cA++; else if (nb === "C") cC++; else if (nb === "G") cG++; else if (nb === "T") cT++;
    }
    if (ca !== cb) {
      diffs++;
      if (model === "kimura2P" || model === "tamuraNei") {
        const na = ca === "U" ? "T" : ca;
        const nb = cb === "U" ? "T" : cb;
        if ((na === "A" && nb === "G") || (na === "G" && nb === "A")) {
          transitions++;
          purineTs++;
        } else if ((na === "C" && nb === "T") || (na === "T" && nb === "C")) {
          transitions++;
          pyrimidineTs++;
        } else {
          transversions++;
        }
      }
    }
  }

  if (valid === 0) return 0;
  const p = diffs / valid;
  switch (model) {
    case "pDistance":
      return p;
    case "jukesCantor": {
      const term = 1 - (4 / 3) * p;
      return term > 1e-9 ? Math.max(0, -0.75 * Math.log(term)) : p;
    }
    case "kimura2P": {
      const P = transitions / valid;
      const Q = transversions / valid;
      const t1 = 1 - 2 * P - Q;
      const t2 = 1 - 2 * Q;
      return t1 > 1e-9 && t2 > 1e-9 ? Math.max(0, -0.5 * Math.log(t1) - 0.25 * Math.log(t2)) : p;
    }
    case "tamuraNei": {
      const tot = cA + cC + cG + cT;
      if (tot > 0) {
        const gA = cA / tot, gC = cC / tot, gG = cG / tot, gT = cT / tot;
        const gR = gA + gG, gY = gC + gT;
        const P1 = purineTs / valid, P2 = pyrimidineTs / valid, Q = transversions / valid;
        if (gA > 1e-9 && gC > 1e-9 && gG > 1e-9 && gT > 1e-9) {
          const k1 = (2 * gA * gG) / gR;
          const k2 = (2 * gC * gT) / gY;
          const k3 = 2 * (gR * gY - (gA * gG * gY) / gR - (gC * gT * gR) / gY);
          const w1 = 1 - (gR * P1) / (2 * gA * gG) - Q / (2 * gR);
          const w2 = 1 - (gY * P2) / (2 * gC * gT) - Q / (2 * gY);
          const w3 = 1 - Q / (2 * gR * gY);
          if (w1 > 1e-9 && w2 > 1e-9 && w3 > 1e-9) {
            return Math.max(0, -k1 * Math.log(w1) - k2 * Math.log(w2) - k3 * Math.log(w3));
          }
        }
      }
      const P = transitions / valid, Q = transversions / valid;
      const t1 = 1 - 2 * P - Q, t2 = 1 - 2 * Q;
      return t1 > 1e-9 && t2 > 1e-9 ? Math.max(0, -0.5 * Math.log(t1) - 0.25 * Math.log(t2)) : p;
    }
    case "poisson":
      return Math.max(0, -Math.log(1 - Math.min(p, 0.99)));
    case "kimuraProtein": {
      const inner = 1 - p - 0.2 * p * p;
      return inner > 1e-9 ? Math.max(0, -Math.log(inner)) : Math.max(0, -Math.log(1 - Math.min(p, 0.99)));
    }
  }
}

export function computeDistanceMatrix(seqs: string[], columns: number[], model: DistanceModel): number[][] {
  const n = seqs.length;
  const dist = Array.from({ length: n }, () => new Array<number>(n).fill(0));
  for (let i = 0; i < n; i++) {
    for (let j = i + 1; j < n; j++) {
      const d = pairwiseDistance(seqs[i], seqs[j], columns, model);
      dist[i][j] = d;
      dist[j][i] = d;
    }
  }
  return dist;
}

// MARK: - NJ / BioNJ / UPGMA / WPGMA

export function buildNJTree(names: string[], distanceMatrix: number[][], bioNJ = false): PhyloNode {
  let active: PhyloNode[] = names.map((name) => ({ id: uid("leaf"), name, children: [] }));
  let d = distanceMatrix.map((row) => [...row]);
  let v = distanceMatrix.map((row) => [...row]);

  while (active.length > 3) {
    const m = active.length;
    const r = new Array<number>(m).fill(0);
    for (let i = 0; i < m; i++) {
      let s = 0;
      for (let j = 0; j < m; j++) if (i !== j) s += d[i][j];
      r[i] = s;
    }
    let bi = 0, bj = 1, bestQ = Infinity;
    for (let i = 0; i < m; i++) {
      for (let j = i + 1; j < m; j++) {
        const q = (m - 2) * d[i][j] - r[i] - r[j];
        if (q < bestQ) { bestQ = q; bi = i; bj = j; }
      }
    }
    const dij = d[bi][bj];
    const vij = v[bi][bj];
    const limbI = Math.max(0, 0.5 * dij + (r[bi] - r[bj]) / (2 * (m - 2)));
    const limbJ = Math.max(0, dij - limbI);
    const joined: PhyloNode = {
      id: uid("int"),
      name: "",
      children: [
        { ...active[bi], branchLength: limbI },
        { ...active[bj], branchLength: limbJ }
      ]
    };

    const rem: number[] = [];
    for (let k = 0; k < m; k++) if (k !== bi && k !== bj) rem.push(k);

    let lambda = 0.5;
    if (bioNJ && vij > 1e-12) {
      let diffV = 0;
      for (const k of rem) diffV += v[bj][k] - v[bi][k];
      lambda = Math.min(1, Math.max(0, 0.5 + diffV / (2 * (m - 2) * vij)));
    }

    const nc = rem.length + 1;
    const nd = Array.from({ length: nc }, () => new Array<number>(nc).fill(0));
    const nv = Array.from({ length: nc }, () => new Array<number>(nc).fill(0));
    rem.forEach((oi, ni) => {
      rem.forEach((oj, nj) => {
        nd[ni][nj] = d[oi][oj];
        nv[ni][nj] = v[oi][oj];
      });
      const distNew = bioNJ
        ? Math.max(0, lambda * (d[bi][oi] - limbI) + (1 - lambda) * (d[bj][oi] - limbJ))
        : Math.max(0, 0.5 * (d[bi][oi] + d[bj][oi] - dij));
      const varNew = bioNJ
        ? Math.max(0, lambda * v[bi][oi] + (1 - lambda) * v[bj][oi] - lambda * (1 - lambda) * vij)
        : distNew;
      nd[ni][nc - 1] = distNew;
      nd[nc - 1][ni] = distNew;
      nv[ni][nc - 1] = varNew;
      nv[nc - 1][ni] = varNew;
    });

    active = [...rem.map((k) => active[k]), joined];
    d = nd;
    v = nv;
  }

  if (active.length === 3) {
    const d01 = d[0][1], d02 = d[0][2], d12 = d[1][2];
    return {
      id: uid("root"),
      name: "",
      children: [
        { ...active[0], branchLength: Math.max(0, 0.5 * (d01 + d02 - d12)) },
        { ...active[1], branchLength: Math.max(0, 0.5 * (d01 + d12 - d02)) },
        { ...active[2], branchLength: Math.max(0, 0.5 * (d02 + d12 - d01)) }
      ]
    };
  }
  return active[0] ?? { id: uid("root"), name: "", children: [] };
}

export function buildUltrametricTree(names: string[], distanceMatrix: number[][], weightedBySize: boolean): PhyloNode {
  let active: PhyloNode[] = names.map((name) => ({ id: uid("leaf"), name, children: [] }));
  let heights = new Array<number>(names.length).fill(0);
  let sizes = new Array<number>(names.length).fill(1);
  let d = distanceMatrix.map((row) => [...row]);

  while (active.length > 1) {
    const m = active.length;
    let bi = 0, bj = 1, best = Infinity;
    for (let i = 0; i < m; i++) {
      for (let j = i + 1; j < m; j++) {
        if (d[i][j] < best) { best = d[i][j]; bi = i; bj = j; }
      }
    }
    const newH = Math.max(best / 2, heights[bi], heights[bj]);
    const joined: PhyloNode = {
      id: uid("int"),
      name: "",
      children: [
        { ...active[bi], branchLength: Math.max(0, newH - heights[bi]) },
        { ...active[bj], branchLength: Math.max(0, newH - heights[bj]) }
      ]
    };
    const newSize = sizes[bi] + sizes[bj];
    const rem: number[] = [];
    for (let k = 0; k < m; k++) if (k !== bi && k !== bj) rem.push(k);

    const nc = rem.length + 1;
    const nd = Array.from({ length: nc }, () => new Array<number>(nc).fill(0));
    rem.forEach((oi, ni) => {
      rem.forEach((oj, nj) => { nd[ni][nj] = d[oi][oj]; });
      const distNew = weightedBySize
        ? (sizes[bi] * d[bi][oi] + sizes[bj] * d[bj][oi]) / newSize
        : 0.5 * (d[bi][oi] + d[bj][oi]);
      nd[ni][nc - 1] = distNew;
      nd[nc - 1][ni] = distNew;
    });

    active = [...rem.map((k) => active[k]), joined];
    heights = [...rem.map((k) => heights[k]), newH];
    sizes = [...rem.map((k) => sizes[k]), newSize];
    d = nd;
  }

  return active[0];
}

// MARK: - 树拓扑操作（Midpoint Root / Outgroup Reroot / Ladderize）

export function ladderize(node: PhyloNode, ascending = false): PhyloNode {
  if (node.children.length === 0) return node;
  const kids = node.children.map((c) => ladderize(c, ascending));
  kids.sort((a, b) => {
    const ca = leafCount(a), cb = leafCount(b);
    if (ca !== cb) return ascending ? ca - cb : cb - ca;
    return leafNames(a)[0].localeCompare(leafNames(b)[0]);
  });
  return { ...node, children: kids };
}

interface AdjEdge { to: string; length: number; support?: number; }

function buildUndirectedGraph(root: PhyloNode): {
  adj: Map<string, AdjEdge[]>;
  names: Map<string, string>;
  leaves: string[];
} {
  const adj = new Map<string, AdjEdge[]>();
  const names = new Map<string, string>();
  const leaves: string[] = [];
  const addNode = (id: string, name: string) => {
    if (!adj.has(id)) adj.set(id, []);
    names.set(id, name);
  };
  const walk = (n: PhyloNode) => {
    addNode(n.id, n.name);
    if (n.children.length === 0) leaves.push(n.id);
    for (const c of n.children) {
      addNode(c.id, c.name);
      const len = Math.max(0, c.branchLength ?? 0.001);
      adj.get(n.id)!.push({ to: c.id, length: len, support: c.support });
      adj.get(c.id)!.push({ to: n.id, length: len, support: c.support });
      walk(c);
    }
  };
  walk(root);
  // 若原根度数为 2，合并其两条边以消除冗余伪根
  const rootEdges = adj.get(root.id);
  if (rootEdges && rootEdges.length === 2) {
    const [e1, e2] = rootEdges;
    const mergedLen = e1.length + e2.length;
    const mergedSup = e1.support ?? e2.support;
    adj.set(e1.to, adj.get(e1.to)!.filter((e) => e.to !== root.id));
    adj.set(e2.to, adj.get(e2.to)!.filter((e) => e.to !== root.id));
    adj.get(e1.to)!.push({ to: e2.to, length: mergedLen, support: mergedSup });
    adj.get(e2.to)!.push({ to: e1.to, length: mergedLen, support: mergedSup });
    adj.delete(root.id);
  }
  return { adj, names, leaves };
}

function buildRootedFromSplitEdge(
  adj: Map<string, AdjEdge[]>,
  names: Map<string, string>,
  u: string,
  v: string,
  lenU: number,
  lenV: number,
  sup?: number
): PhyloNode {
  const buildSub = (curr: string, parent: string, bl: number, s?: number): PhyloNode => {
    const edges = (adj.get(curr) ?? []).filter((e) => e.to !== parent);
    const children = edges.map((e) => buildSub(e.to, curr, e.length, e.support));
    return {
      id: curr,
      name: children.length === 0 ? (names.get(curr) ?? "") : "",
      branchLength: bl,
      support: children.length > 0 ? s : undefined,
      children
    };
  };
  return {
    id: uid("root"),
    name: "",
    children: [
      buildSub(u, v, Math.max(0, lenU), sup),
      buildSub(v, u, Math.max(0, lenV), sup)
    ]
  };
}

export function midpointRoot(root: PhyloNode): PhyloNode {
  if (leafCount(root) < 3) return root;
  const { adj, names, leaves } = buildUndirectedGraph(root);

  const farthestFrom = (start: string) => {
    const dist = new Map<string, number>([[start, 0]]);
    const parent = new Map<string, string>();
    const edgeLen = new Map<string, number>();
    const stack = [start];
    let farNode = start;
    let maxD = -1;
    while (stack.length > 0) {
      const u = stack.pop()!;
      const du = dist.get(u)!;
      if (du > maxD) { maxD = du; farNode = u; }
      for (const e of adj.get(u) ?? []) {
        if (!dist.has(e.to)) {
          dist.set(e.to, du + e.length);
          parent.set(e.to, u);
          edgeLen.set(e.to, e.length);
          stack.push(e.to);
        }
      }
    }
    return { farNode, maxD, parent, edgeLen };
  };

  const p1 = farthestFrom(leaves[0]);
  const p2 = farthestFrom(p1.farNode);
  const path: string[] = [];
  let cur: string | undefined = p2.farNode;
  while (cur !== undefined) {
    path.push(cur);
    cur = p2.parent.get(cur);
  }
  const half = p2.maxD / 2;
  let acc = 0;
  for (let i = 0; i < path.length - 1; i++) {
    const u = path[i];
    const v = path[i + 1];
    const e = (adj.get(u) ?? []).find((x) => x.to === v);
    const len = e?.length ?? 0;
    if (acc + len >= half || i === path.length - 2) {
      const dToU = Math.max(0, half - acc);
      const dToV = Math.max(0, len - dToU);
      return buildRootedFromSplitEdge(adj, names, u, v, dToU, dToV, e?.support);
    }
    acc += len;
  }
  return root;
}

export function rerootOutgroup(root: PhyloNode, outgroupNodeId: string): PhyloNode {
  if (root.id === outgroupNodeId) return root;
  const { adj, names } = buildUndirectedGraph(root);
  const edges = adj.get(outgroupNodeId);
  if (!edges || edges.length === 0) return root;
  const targetEdge = edges[0];
  return buildRootedFromSplitEdge(
    adj,
    names,
    outgroupNodeId,
    targetEdge.to,
    targetEdge.length / 2,
    targetEdge.length / 2,
    targetEdge.support
  );
}

// MARK: - Bootstrap 规范化二分支持率

function extractCanonicalSplits(root: PhyloNode, allTaxa: string[], anchor: string): Set<string> {
  const splits = new Set<string>();
  const allSet = new Set(allTaxa);
  const collect = (node: PhyloNode): string[] => {
    if (node.children.length === 0) return [node.name];
    const sub = node.children.flatMap(collect);
    const compSize = allSet.size - sub.length;
    if (sub.length >= 2 && compSize >= 2) {
      const hasAnchor = sub.includes(anchor);
      const canon = hasAnchor ? allTaxa.filter((t) => !sub.includes(t)) : [...sub];
      canon.sort();
      splits.add(canon.join("\u0001"));
    }
    return sub;
  };
  collect(root);
  return splits;
}

function attachSupports(
  node: PhyloNode,
  allTaxa: string[],
  anchor: string,
  counts: Map<string, number>,
  replicates: number,
  isRoot: boolean
): PhyloNode {
  if (node.children.length === 0) return node;
  const children = node.children.map((c) => attachSupports(c, allTaxa, anchor, counts, replicates, false));
  let support = node.support;
  if (!isRoot) {
    const sub = leafNames(node);
    const compSize = allTaxa.length - sub.length;
    if (sub.length >= 2 && compSize >= 2) {
      const hasAnchor = sub.includes(anchor);
      const canon = hasAnchor ? allTaxa.filter((t) => !sub.includes(t)) : [...sub];
      canon.sort();
      const hit = counts.get(canon.join("\u0001")) ?? 0;
      support = (hit / replicates) * 100;
    }
  }
  return { ...node, support, children };
}

export function buildDistanceTree(
  alignment: AlignmentResult,
  method: TreeMethod,
  model: DistanceModel,
  bootstrapReplicates = 100,
  seed = 42
): PhyloNode {
  const seqs = alignment.sequences;
  if (seqs.length < 3) throw new Error("At least 3 sequences are required to build a tree.");
  const nCols = alignment.statistics.alignmentLength;
  if (nCols === 0) throw new Error("Alignment length is zero.");
  const rawSeqs = seqs.map((s) => s.rawSequence);
  const names = seqs.map((s) => s.name);
  const allCols = Array.from({ length: nCols }, (_, i) => i);

  const cluster = (dist: number[][]) => {
    if (method === "bionj") return buildNJTree(names, dist, true);
    if (method === "upgma") return buildUltrametricTree(names, dist, true);
    if (method === "wpgma") return buildUltrametricTree(names, dist, false);
    return buildNJTree(names, dist, false);
  };

  let baseTree = cluster(computeDistanceMatrix(rawSeqs, allCols, model));

  if (bootstrapReplicates > 0) {
    const anchor = [...names].sort()[0];
    const splitCounts = new Map<string, number>();
    const rng = createRNG(seed);
    for (let rep = 0; rep < bootstrapReplicates; rep++) {
      const sampled = Array.from({ length: nCols }, () => Math.floor(rng() * nCols));
      const repTree = cluster(computeDistanceMatrix(rawSeqs, sampled, model));
      for (const s of extractCanonicalSplits(repTree, names, anchor)) {
        splitCounts.set(s, (splitCounts.get(s) ?? 0) + 1);
      }
    }
    baseTree = attachSupports(baseTree, names, anchor, splitCounts, bootstrapReplicates, true);
  }

  if (method === "upgma" || method === "wpgma") {
    return ladderize(baseTree, false);
  }
  return ladderize(midpointRoot(baseTree), false);
}

// MARK: - 最大简约法 MP（Fitch 位掩码 + 逐步加枝 + NNI + Bootstrap）

const AA_BITS = new Map<string, number>("ARNDCQEGHILKMFPSTWYV".split("").map((c, i) => [c, 1 << i]));

function encodeMask(ch: string, nuc: boolean): number {
  if (nuc) {
    switch (ch) {
      case "A": return 1; case "C": return 2; case "G": return 4; case "T": case "U": return 8;
      case "R": return 5; case "Y": return 10; case "S": return 6; case "W": return 9;
      case "K": return 12; case "M": return 3; case "B": return 14; case "D": return 13;
      case "H": return 11; case "V": return 7; default: return 15;
    }
  }
  return AA_BITS.get(ch) ?? ((1 << 20) - 1);
}

interface UnrootedMP { nTaxa: number; adj: number[][]; }
interface SitePattern { states: number[]; weight: number; }

function cloneMP(t: UnrootedMP): UnrootedMP {
  return { nTaxa: t.nTaxa, adj: t.adj.map((a) => [...a]) };
}

function fitchScore(tree: UnrootedMP, patterns: SitePattern[], activeLimit: number): number {
  if (patterns.length === 0) return 0;
  const root = tree.nTaxa;
  const nNodes = tree.adj.length;
  const parent = new Int32Array(nNodes).fill(-1);
  const order: number[] = [];
  const stack = [root];
  parent[root] = root;
  while (stack.length > 0) {
    const u = stack.pop()!;
    order.push(u);
    for (const v of tree.adj[u]) {
      if (v === parent[u] || (v < tree.nTaxa && v >= activeLimit)) continue;
      parent[v] = u;
      stack.push(v);
    }
  }
  const kids: number[][] = Array.from({ length: nNodes }, () => []);
  for (const u of order) if (u !== root) kids[parent[u]].push(u);

  const states = new Int32Array(nNodes);
  let total = 0;
  for (const pat of patterns) {
    let steps = 0;
    for (let idx = order.length - 1; idx >= 0; idx--) {
      const u = order[idx];
      if (u < tree.nTaxa) {
        states[u] = pat.states[u];
      } else {
        const ch = kids[u];
        if (ch.length === 2) {
          const inter = states[ch[0]] & states[ch[1]];
          if (inter !== 0) states[u] = inter;
          else { states[u] = states[ch[0]] | states[ch[1]]; steps++; }
        } else if (ch.length === 3) {
          const i01 = states[ch[0]] & states[ch[1]];
          const m01 = i01 !== 0 ? i01 : (steps++, states[ch[0]] | states[ch[1]]);
          const i012 = m01 & states[ch[2]];
          states[u] = i012 !== 0 ? i012 : (steps++, m01 | states[ch[2]]);
        } else if (ch.length === 1) {
          states[u] = states[ch[0]];
        }
      }
    }
    total += steps * pat.weight;
  }
  return total;
}

function compressPatterns(encoded: number[][], columns: number[], informativeOnly: boolean): SitePattern[] {
  const nTaxa = encoded.length;
  const map = new Map<string, SitePattern>();
  for (const col of columns) {
    const st = new Array<number>(nTaxa);
    for (let t = 0; t < nTaxa; t++) st[t] = encoded[t][col];
    if (informativeOnly) {
      const freq = new Map<number, number>();
      for (const s of st) if (s > 0 && (s & (s - 1)) === 0) freq.set(s, (freq.get(s) ?? 0) + 1);
      let multi = 0;
      for (const c of freq.values()) if (c >= 2) multi++;
      if (multi < 2) continue;
    }
    const key = st.join(",");
    const hit = map.get(key);
    if (hit) hit.weight++;
    else map.set(key, { states: st, weight: 1 });
  }
  return Array.from(map.values());
}

function inferMPUnrooted(encoded: number[][], columns: number[]): UnrootedMP {
  const nTaxa = encoded.length;
  let patterns = compressPatterns(encoded, columns, true);
  if (patterns.length === 0) patterns = compressPatterns(encoded, columns, false);

  const addEdge = (t: UnrootedMP, u: number, v: number) => { t.adj[u].push(v); t.adj[v].push(u); };
  const remEdge = (t: UnrootedMP, u: number, v: number) => {
    t.adj[u] = t.adj[u].filter((x) => x !== v);
    t.adj[v] = t.adj[v].filter((x) => x !== u);
  };

  let tree: UnrootedMP = { nTaxa, adj: Array.from({ length: nTaxa + 1 }, () => []) };
  addEdge(tree, nTaxa, 0);
  addEdge(tree, nTaxa, 1);
  addEdge(tree, nTaxa, 2);

  for (let taxon = 3; taxon < nTaxa; taxon++) {
    const edges: [number, number][] = [];
    for (let u = 0; u < tree.adj.length; u++) {
      for (const v of tree.adj[u]) if (u < v) edges.push([u, v]);
    }
    let bestEdge = edges[0];
    let bestScore = Infinity;
    for (const [u, v] of edges) {
      const trial = cloneMP(tree);
      const ni = trial.adj.length;
      trial.adj.push([]);
      remEdge(trial, u, v);
      addEdge(trial, u, ni);
      addEdge(trial, v, ni);
      addEdge(trial, taxon, ni);
      const sc = fitchScore(trial, patterns, taxon + 1);
      if (sc < bestScore) { bestScore = sc; bestEdge = [u, v]; }
    }
    const ni = tree.adj.length;
    tree.adj.push([]);
    remEdge(tree, bestEdge[0], bestEdge[1]);
    addEdge(tree, bestEdge[0], ni);
    addEdge(tree, bestEdge[1], ni);
    addEdge(tree, taxon, ni);
  }

  let curScore = fitchScore(tree, patterns, nTaxa);
  for (let pass = 0; pass < 40; pass++) {
    let improved = false;
    for (let u = nTaxa; u < tree.adj.length && !improved; u++) {
      for (const v of tree.adj[u]) {
        if (v < nTaxa || u >= v) continue;
        const uO = tree.adj[u].filter((x) => x !== v);
        const vO = tree.adj[v].filter((x) => x !== u);
        if (uO.length !== 2 || vO.length !== 2) continue;
        const b = uO[1];
        for (const target of [vO[0], vO[1]]) {
          const trial = cloneMP(tree);
          remEdge(trial, u, b);
          remEdge(trial, v, target);
          addEdge(trial, u, target);
          addEdge(trial, v, b);
          const sc = fitchScore(trial, patterns, nTaxa);
          if (sc < curScore) {
            tree = trial;
            curScore = sc;
            improved = true;
            break;
          }
        }
        if (improved) break;
      }
    }
    if (!improved) break;
  }
  return tree;
}

export function buildMaximumParsimonyTree(
  alignment: AlignmentResult,
  bootstrapReplicates = 100,
  seed = 42
): PhyloNode {
  const seqs = alignment.sequences;
  if (seqs.length < 3) throw new Error("At least 3 sequences are required.");
  const nCols = alignment.statistics.alignmentLength;
  if (nCols === 0) throw new Error("Alignment length is zero.");
  const nuc = isNucleic(alignment.sequenceType);
  const encoded = seqs.map((s) => s.rawSequence.toUpperCase().split("").map((c) => encodeMask(c, nuc)));
  const names = seqs.map((s) => s.name);
  const allCols = Array.from({ length: nCols }, (_, i) => i);

  const toPhylo = (t: UnrootedMP, withLengths: boolean): PhyloNode => {
    const root = t.nTaxa;
    const nNodes = t.adj.length;
    const parent = new Int32Array(nNodes).fill(-1);
    const order: number[] = [];
    const stack = [root];
    parent[root] = root;
    while (stack.length > 0) {
      const u = stack.pop()!;
      order.push(u);
      for (const v of t.adj[u]) if (v !== parent[u]) { parent[v] = u; stack.push(v); }
    }
    const kids: number[][] = Array.from({ length: nNodes }, () => []);
    for (const u of order) if (u !== root) kids[parent[u]].push(u);

    const changes = new Float64Array(nNodes);
    if (withLengths) {
      const pats = compressPatterns(encoded, allCols, false);
      const up = new Int32Array(nNodes);
      const fin = new Int32Array(nNodes);
      for (const pat of pats) {
        for (let idx = order.length - 1; idx >= 0; idx--) {
          const u = order[idx];
          if (u < t.nTaxa) up[u] = pat.states[u];
          else {
            const ch = kids[u];
            if (ch.length === 2) {
              const inter = up[ch[0]] & up[ch[1]];
              up[u] = inter !== 0 ? inter : (up[ch[0]] | up[ch[1]]);
            } else if (ch.length === 3) {
              const i01 = up[ch[0]] & up[ch[1]];
              const m01 = i01 !== 0 ? i01 : (up[ch[0]] | up[ch[1]]);
              const i012 = m01 & up[ch[2]];
              up[u] = i012 !== 0 ? i012 : (m01 | up[ch[2]]);
            } else if (ch.length === 1) up[u] = up[ch[0]];
          }
        }
        fin[root] = up[root] !== 0 ? (up[root] & -up[root]) : 1;
        for (const u of order) {
          if (u === root) continue;
          const ps = fin[parent[u]];
          if ((up[u] & ps) !== 0) fin[u] = ps;
          else { fin[u] = up[u] !== 0 ? (up[u] & -up[u]) : ps; changes[u] += pat.weight; }
        }
      }
    }
    const denom = Math.max(1, nCols);
    const build = (u: number): PhyloNode => {
      if (u < t.nTaxa) return { id: uid("leaf"), name: names[u], branchLength: withLengths ? changes[u] / denom : 0.01, children: [] };
      return {
        id: uid("int"),
        name: "",
        branchLength: u === root ? undefined : (withLengths ? changes[u] / denom : 0.01),
        children: kids[u].map(build)
      };
    };
    return build(root);
  };

  let baseTree = toPhylo(inferMPUnrooted(encoded, allCols), true);
  if (bootstrapReplicates > 0) {
    const anchor = [...names].sort()[0];
    const splitCounts = new Map<string, number>();
    const rng = createRNG(seed);
    for (let rep = 0; rep < bootstrapReplicates; rep++) {
      const sampled = Array.from({ length: nCols }, () => Math.floor(rng() * nCols));
      const repTree = toPhylo(inferMPUnrooted(encoded, sampled), false);
      for (const s of extractCanonicalSplits(repTree, names, anchor)) {
        splitCounts.set(s, (splitCounts.get(s) ?? 0) + 1);
      }
    }
    baseTree = attachSupports(baseTree, names, anchor, splitCounts, bootstrapReplicates, true);
  }
  return ladderize(midpointRoot(baseTree), false);
}

// MARK: - 树布局与矢量 SVG 导出

export interface TreeLayoutOptions {
  layoutMode: "rectangular" | "circular";
  branchStyle: "phylogram" | "cladogram";
  showSupport: boolean;
  supportThreshold: number;
  width?: number;
  height?: number;
}

export interface LayoutNode {
  node: PhyloNode;
  x: number;
  y: number;
  angle: number;
  radius: number;
  parentId?: string;
}

export function computeTreeLayout(root: PhyloNode, opts: TreeLayoutOptions): {
  nodes: LayoutNode[];
  width: number;
  height: number;
  maxDepth: number;
} {
  const nLeaves = Math.max(1, leafCount(root));
  const width = opts.width ?? (opts.layoutMode === "circular" ? 760 : 880);
  const height = opts.height ?? (opts.layoutMode === "circular" ? 760 : Math.max(360, nLeaves * 32 + 90));

  const depthMap = new Map<string, number>();
  let maxDepth = 0;
  const calcDepth = (n: PhyloNode, acc: number) => {
    const d = opts.branchStyle === "cladogram" ? acc : acc + Math.max(0, n.branchLength ?? 0);
    depthMap.set(n.id, d);
    if (d > maxDepth) maxDepth = d;
    for (const c of n.children) calcDepth(c, opts.branchStyle === "cladogram" ? acc + 1 : d);
  };
  calcDepth(root, 0);
  if (maxDepth < 1e-9) maxDepth = 1;

  // Cladogram 叶节点对齐到最大深度
  if (opts.branchStyle === "cladogram") {
    const alignLeaves = (n: PhyloNode) => {
      if (n.children.length === 0) depthMap.set(n.id, maxDepth);
      else n.children.forEach(alignLeaves);
    };
    alignLeaves(root);
  }

  const yMap = new Map<string, number>();
  let leafIdx = 0;
  const assignY = (n: PhyloNode): number => {
    if (n.children.length === 0) {
      const v = leafIdx++;
      yMap.set(n.id, v);
      return v;
    }
    const ys = n.children.map(assignY);
    const mid = (Math.min(...ys) + Math.max(...ys)) / 2;
    yMap.set(n.id, mid);
    return mid;
  };
  assignY(root);

  const nodes: LayoutNode[] = [];
  const padL = 44, padR = 220, padT = 36, padB = 54;
  const drawW = Math.max(200, width - padL - padR);
  const drawH = Math.max(180, height - padT - padB);
  const cx = width / 2, cy = height / 2;
  const maxR = Math.min(width, height) / 2 - 115;

  const collect = (n: PhyloNode, parentId?: string) => {
    const d = depthMap.get(n.id) ?? 0;
    const yi = yMap.get(n.id) ?? 0;
    const fracX = d / maxDepth;
    if (opts.layoutMode === "rectangular") {
      const x = padL + fracX * drawW;
      const y = nLeaves > 1 ? padT + (yi / (nLeaves - 1)) * drawH : padT + drawH / 2;
      nodes.push({ node: n, x, y, angle: 0, radius: 0, parentId });
    } else {
      const angle = (yi / nLeaves) * Math.PI * 2 - Math.PI / 2;
      const radius = fracX * Math.max(80, maxR);
      nodes.push({
        node: n,
        x: cx + Math.cos(angle) * radius,
        y: cy + Math.sin(angle) * radius,
        angle,
        radius,
        parentId
      });
    }
    for (const c of n.children) collect(c, n.id);
  };
  collect(root);
  return { nodes, width, height, maxDepth };
}

export function exportTreeSVG(root: PhyloNode, opts: TreeLayoutOptions): string {
  const { nodes, width, height, maxDepth } = computeTreeLayout(root, opts);
  const byId = new Map(nodes.map((n) => [n.node.id, n]));
  const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  const parts: string[] = [
    `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">`,
    `<rect width="100%" height="100%" fill="#ffffff"/>`,
    `<g stroke="#1e293b" stroke-width="1.5" fill="none" stroke-linecap="round">`
  ];

  const cx = width / 2, cy = height / 2;
  for (const ln of nodes) {
    if (!ln.parentId) continue;
    const p = byId.get(ln.parentId);
    if (!p) continue;
    if (opts.layoutMode === "rectangular") {
      parts.push(`<path d="M ${p.x.toFixed(1)} ${p.y.toFixed(1)} V ${ln.y.toFixed(1)} H ${ln.x.toFixed(1)}"/>`);
    } else {
      const xMid = cx + Math.cos(ln.angle) * p.radius;
      const yMid = cy + Math.sin(ln.angle) * p.radius;
      const sweep = ln.angle >= p.angle ? 1 : 0;
      const arc = p.radius > 0.5
        ? `A ${p.radius.toFixed(1)} ${p.radius.toFixed(1)} 0 0 ${sweep} ${xMid.toFixed(1)} ${yMid.toFixed(1)} `
        : "";
      parts.push(`<path d="M ${p.x.toFixed(1)} ${p.y.toFixed(1)} ${arc}L ${ln.x.toFixed(1)} ${ln.y.toFixed(1)}"/>`);
    }
  }
  parts.push(`</g><g font-family="Arial, sans-serif" font-size="12" fill="#0f172a">`);
  for (const ln of nodes) {
    if (ln.node.children.length === 0) {
      if (opts.layoutMode === "rectangular") {
        parts.push(`<text x="${(ln.x + 8).toFixed(1)}" y="${(ln.y + 4).toFixed(1)}">${esc(ln.node.name)}</text>`);
      } else {
        const deg = (ln.angle * 180) / Math.PI;
        const flip = deg > 90 || deg < -90;
        const rot = flip ? deg + 180 : deg;
        const anchor = flip ? "end" : "start";
        const tx = cx + Math.cos(ln.angle) * (ln.radius + 8);
        const ty = cy + Math.sin(ln.angle) * (ln.radius + 8);
        parts.push(`<text x="${tx.toFixed(1)}" y="${ty.toFixed(1)}" text-anchor="${anchor}" transform="rotate(${rot.toFixed(1)} ${tx.toFixed(1)} ${ty.toFixed(1)})">${esc(ln.node.name)}</text>`);
      }
    } else if (opts.showSupport && ln.node.support !== undefined) {
      const val = ln.node.support <= 1 ? ln.node.support * 100 : ln.node.support;
      if (val >= opts.supportThreshold) {
        parts.push(`<text x="${(ln.x - 4).toFixed(1)}" y="${(ln.y - 4).toFixed(1)}" text-anchor="end" font-size="10" fill="#2563eb">${Math.round(val)}</text>`);
      }
    }
  }
  if (opts.branchStyle === "phylogram") {
    const scaleBarVal = Math.max(0.001, Number((maxDepth / 5).toPrecision(1)));
    const drawW = width - 264;
    const barPx = opts.layoutMode === "rectangular" ? (scaleBarVal / maxDepth) * drawW : 80;
    parts.push(`<line x1="44" y1="${height - 22}" x2="${(44 + barPx).toFixed(1)}" y2="${height - 22}" stroke="#475569" stroke-width="1.5"/>`);
    parts.push(`<text x="${(44 + barPx / 2).toFixed(1)}" y="${height - 8}" text-anchor="middle" font-size="10" fill="#475569">${scaleBarVal}</text>`);
  }
  parts.push(`</g></svg>`);
  return parts.join("\n");
}
