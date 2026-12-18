import java.io.File;
import jalview.datamodel.AlignmentI;
import jalview.io.DataSourceType;
import jalview.io.FileFormat;
import jalview.io.FormatAdapter;

public class JalviewBenchDriver {
    public static void main(String[] args) throws Exception {
        if (args.length < 1) {
            System.err.println("Usage: JalviewBenchDriver <fasta>");
            System.exit(2);
        }
        File fasta = new File(args[0]);
        long t0 = System.nanoTime();
        FormatAdapter adapter = new FormatAdapter();
        AlignmentI aln = adapter.readFile(fasta, DataSourceType.FILE, FileFormat.Fasta);
        double ms = (System.nanoTime() - t0) / 1_000_000.0;
        if (aln == null || aln.getHeight() <= 0) {
            System.err.println("ERROR: Jalview FormatAdapter returned empty alignment");
            System.exit(1);
        }
        System.out.printf("{\"sequences\": %d, \"length\": %d, \"load_ms\": %.2f}%n",
                aln.getHeight(), aln.getWidth(), ms);
    }
}
