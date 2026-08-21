import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;

/**
 * Migration of CBACT04C / 1300-COMPUTE-INTEREST.
 *
 * <p>Legacy statement (app/cbl/CBACT04C.cbl):
 *
 * <pre>
 *     COMPUTE WS-MONTHLY-INT
 *      = ( TRAN-CAT-BAL * DIS-INT-RATE) / 1200
 * </pre>
 *
 * <p>The declarations that fix its arithmetic:
 *
 * <pre>
 *     TRAN-CAT-BAL    PIC S9(09)V99   (app/cpy/CVTRA01Y.cpy)
 *     DIS-INT-RATE    PIC S9(04)V99   (app/cpy/CVTRA02Y.cpy)
 *     WS-MONTHLY-INT  PIC S9(09)V99   (CBACT04C WORKING-STORAGE)
 * </pre>
 *
 * <p>All three are USAGE DISPLAY signed fixed-point decimals with scale 2 --
 * not binary floating point. Consequences reproduced here:
 *
 * <ul>
 *   <li>the product and the quotient are exact rational arithmetic on scaled
 *       integers; nothing is evaluated in {@code double};
 *   <li>the COMPUTE carries no ROUNDED phrase, so the quotient is
 *       <em>truncated toward zero</em> at the receiving field's scale of 2 --
 *       it is not rounded half-up. 0.00583... stores as 0.00, and
 *       -0.00583... stores as -0.00 (i.e. zero);
 *   <li>the receiving field holds only 9 integer digits, and the COMPUTE
 *       carries no ON SIZE ERROR phrase, so a result that overflows loses its
 *       high-order digits and keeps its sign. The largest in-range operands,
 *       999999999.99 and 9999.99, give an exact quotient of
 *       8333324999.91666..., which CBACT04C stores as 333324999.91.
 * </ul>
 *
 * <p>Truncating the exact quotient at scale 2 is equivalent to what GnuCOBOL
 * does (it truncates the division at scale 2 + 18 and then truncates again on
 * the store, and nested truncation toward zero equals a single truncation at
 * the coarser scale).
 *
 * <p>Stdin/stdout contract: migration/CONTRACT.md.
 */
public final class MonthlyInterest {

    /** Scale-2 units per unit: both operands are stored with two decimals. */
    private static final BigInteger DIVISOR = BigInteger.valueOf(120_000L);

    /** Capacity of PIC S9(09)V99 expressed in scale-2 units: 10^11. */
    private static final BigInteger CAPACITY = BigInteger.TEN.pow(11);

    private MonthlyInterest() {
    }

    /**
     * The migrated computation: {@code (TRAN-CAT-BAL * DIS-INT-RATE) / 1200}
     * stored into PIC S9(09)V99.
     *
     * @param balanceScaled2 TRAN-CAT-BAL in units of 0.01
     * @param rateScaled2    DIS-INT-RATE in units of 0.01
     * @return WS-MONTHLY-INT in units of 0.01, after truncation and after the
     *         high-order truncation performed by the store
     */
    static BigInteger computeInterest(BigInteger balanceScaled2,
                                      BigInteger rateScaled2) {
        // (bal * rate) / 1200, exact, then truncated toward zero at scale 2:
        //   bal*rate has scale 4, so the scale-2 result is
        //   (bal_2 * rate_2) / (1200 * 100).
        BigInteger truncated =
                balanceScaled2.multiply(rateScaled2).divide(DIVISOR);
        // The store keeps the low-order 11 digits and the sign.
        return truncated.abs().mod(CAPACITY).multiply(
                BigInteger.valueOf(truncated.signum() < 0 ? -1 : 1));
    }

    public static void main(String[] args) throws IOException {
        BufferedReader in = new BufferedReader(
                new InputStreamReader(System.in, StandardCharsets.UTF_8));
        BufferedWriter out = new BufferedWriter(
                new OutputStreamWriter(System.out, StandardCharsets.UTF_8));
        int lineNo = 0;
        String line;
        while ((line = in.readLine()) != null) {
            lineNo++;
            if (line.isEmpty()) {
                continue;
            }
            try {
                out.write(process(line));
                out.write('\n');
            } catch (IllegalArgumentException e) {
                System.err.println("line " + lineNo + ": " + e.getMessage());
                out.flush();
                System.exit(1);
            }
        }
        out.flush();
    }

    /** Builds one output line: {@code <input><TAB><result>}. */
    static String process(String line) {
        // The reference reads a fixed 22-character field; anything beyond it
        // is padding and is not part of the echoed input.
        if (line.length() < 22) {
            throw new IllegalArgumentException("short input: " + line);
        }
        String input = line.substring(0, 22);
        BigInteger balance = parseFixed(input.substring(0, 13), 9);
        if (input.charAt(13) != '|') {
            throw new IllegalArgumentException("missing separator: " + input);
        }
        BigInteger rate = parseFixed(input.substring(14, 22), 4);
        return input + '\t' + render(computeInterest(balance, rate));
    }

    /**
     * Parses {@code <sign><intDigits digits>.<2 digits>} into scale-2 units.
     */
    private static BigInteger parseFixed(String text, int intDigits) {
        if (text.length() != intDigits + 4) {
            throw new IllegalArgumentException("bad width: " + text);
        }
        char sign = text.charAt(0);
        if (sign != '+' && sign != '-') {
            throw new IllegalArgumentException("bad sign: " + text);
        }
        if (text.charAt(1 + intDigits) != '.') {
            throw new IllegalArgumentException("bad decimal point: " + text);
        }
        String digits = text.substring(1, 1 + intDigits)
                + text.substring(2 + intDigits);
        for (int i = 0; i < digits.length(); i++) {
            if (digits.charAt(i) < '0' || digits.charAt(i) > '9') {
                throw new IllegalArgumentException("bad digit: " + text);
            }
        }
        BigInteger magnitude = new BigInteger(digits);
        return sign == '-' ? magnitude.negate() : magnitude;
    }

    /**
     * Renders WS-MONTHLY-INT the way the reference does: an explicit sign,
     * then the field's 9 integer digits and 2 decimal digits.
     */
    private static String render(BigInteger scaled2) {
        String digits = scaled2.abs().toString();
        while (digits.length() < 11) {
            digits = "0" + digits;
        }
        return (scaled2.signum() < 0 ? "-" : "+")
                + digits.substring(0, digits.length() - 2)
                + "."
                + digits.substring(digits.length() - 2);
    }
}
