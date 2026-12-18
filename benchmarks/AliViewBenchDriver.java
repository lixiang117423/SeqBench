import java.io.File;
import aliview.alignment.Alignment;
import aliview.importer.AlignmentFactory;

public class AliViewBenchDriver {
    public static void main(String[] args) {
        if (args.length < 1) {
            System.err.println("Usage: AliViewBenchDriver <fasta>");
            System.exit(2);
        }
        long t0 = System.nanoTime();
        Alignment aln = AlignmentFactory.createNewAlignment(new File(args[0]));
        double ms = (System.nanoTime() - t0) / 1_000_000.0;
        System.out.printf("{\"sequences\": %d, \"length\": %d, \"load_ms\": %.2f}%n",
                aln.getSize(), aln.getMaximumSequenceLength(), ms);
    }
}
