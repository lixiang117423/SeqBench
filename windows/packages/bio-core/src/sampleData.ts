import { SequenceRecord, uid } from "./models";

export function demoDNASequences(): SequenceRecord[] {
  const base =
    "ATGGCTAGCAAAGGAGAAGAACTTTTCACTGGAGTTGTCCCAATTCTTGTTGAATTAGATGGTGATGTTAATGGGCACAAATTTTCTGTCAGTGGAGAGGGTGAAGGTGATGCAACATACGGAAAACTTACCCTTAAATTTATTTGCACTACTGGAAAACTACCTGTTCCATGGCCAACACTTGTCACTACTTTCTCTTATGGTGTTCAATGCTTTTCCCGTTATCCGGATCATATGAAACGGCATGACTTTTTCAAGAGTGCCATGCCCGAAGGTTATGTACAGGAACGCACTATATCTTTCAAAGATGACGGGAACTACAAGACGCGTGCTGAAGTCAAGTTTGAAGGTGATACC";

  const mutate = (seq: string, edits: [number, string][]): string => {
    const arr = seq.split("");
    for (const [pos, ch] of edits) {
      if (pos >= 0 && pos < arr.length) arr[pos] = ch;
    }
    return arr.join("");
  };

  return [
    { id: uid("seq"), name: "Gmax_WRKY1_A", description: "Clade A reference", rawSequence: base, type: "dna", features: [] },
    { id: uid("seq"), name: "Gmax_WRKY1_B", description: "Clade A homolog", rawSequence: mutate(base, [[15, "G"], [48, "C"], [120, "T"]]), type: "dna", features: [] },
    { id: uid("seq"), name: "Gsoja_WRKY1", description: "Wild soybean Clade A", rawSequence: mutate(base, [[15, "G"], [48, "C"], [210, "A"], [290, "G"]]), type: "dna", features: [] },
    { id: uid("seq"), name: "Gmax_WRKY2_A", description: "Clade B member 1", rawSequence: mutate(base, [[30, "C"], [60, "G"], [90, "T"], [150, "C"], [240, "A"]]), type: "dna", features: [] },
    { id: uid("seq"), name: "Gmax_WRKY2_B", description: "Clade B member 2", rawSequence: mutate(base, [[30, "C"], [60, "G"], [90, "T"], [150, "C"], [240, "A"], [300, "T"]]), type: "dna", features: [] },
    { id: uid("seq"), name: "Pvu_WRKY2", description: "Common bean Clade B", rawSequence: mutate(base, [[30, "C"], [60, "G"], [90, "T"], [150, "C"], [180, "G"], [270, "C"]]), type: "dna", features: [] },
    { id: uid("seq"), name: "Athal_WRKY_Out1", description: "Arabidopsis outgroup 1", rawSequence: mutate(base, [[12, "C"], [36, "T"], [72, "A"], [108, "G"], [144, "T"], [192, "C"], [252, "G"], [312, "A"]]), type: "dna", features: [] },
    { id: uid("seq"), name: "Athal_WRKY_Out2", description: "Arabidopsis outgroup 2", rawSequence: mutate(base, [[12, "C"], [36, "T"], [72, "A"], [108, "G"], [144, "T"], [192, "C"], [252, "G"], [312, "A"], [330, "C"]]), type: "dna", features: [] }
  ];
}

export function demoProteinSequences(): SequenceRecord[] {
  const base =
    "MASKGEELFTGVVPILVELDGDVNGHKFSVSGEGEGDATYGKLTLKFICTTGKLPVPWPTLVTTFSYGVQCFSRYPDHMKRHDFFKSAMPEGYVQERTISFKDDGNYKTRAEVKFEGDTLVNRIELKGIDFKEDGNILGHKLEYNYNSHNVYIMADKQKNGIKVNFKIRHNIEDGSVQLADHYQQNTPIGDGPVLLPDNHYLSTQSALSKDPNEKRDHMVLLEFVTAAGITHGMDELYK";
  const mutate = (seq: string, edits: [number, string][]): string => {
    const arr = seq.split("");
    for (const [pos, ch] of edits) if (pos >= 0 && pos < arr.length) arr[pos] = ch;
    return arr.join("");
  };

  return [
    { id: uid("seq"), name: "NLR_Soy1", description: "Soybean NLR 1", rawSequence: base, type: "protein", features: [] },
    { id: uid("seq"), name: "NLR_Soy2", description: "Soybean NLR 2", rawSequence: mutate(base, [[10, "A"], [45, "K"], [110, "E"]]), type: "protein", features: [] },
    { id: uid("seq"), name: "NLR_WildSoy", description: "G. soja NLR", rawSequence: mutate(base, [[10, "A"], [45, "K"], [155, "V"]]), type: "protein", features: [] },
    { id: uid("seq"), name: "NLR_Bean", description: "Phaseolus NLR", rawSequence: mutate(base, [[20, "I"], [66, "D"], [120, "R"], [180, "S"]]), type: "protein", features: [] },
    { id: uid("seq"), name: "NLR_Medicago", description: "Medicago NLR", rawSequence: mutate(base, [[20, "I"], [66, "D"], [120, "R"], [180, "S"], [210, "Q"]]), type: "protein", features: [] },
    { id: uid("seq"), name: "NLR_Athal_Out", description: "Arabidopsis outgroup", rawSequence: mutate(base, [[5, "V"], [33, "T"], [77, "N"], [130, "L"], [175, "K"], [205, "D"]]), type: "protein", features: [] }
  ];
}
