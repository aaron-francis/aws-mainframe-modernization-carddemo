      ******************************************************************
      * Program     : INTORCL.CBL
      * Function    : Reference oracle for the migration of
      *               CBACT04C / 1300-COMPUTE-INTEREST.
      *
      * This driver exists only to expose a seam (CONTRACT/PROMPT §2.3).
      * It declares the *same* data items, with the same PICTURE and
      * USAGE clauses, that CBACT04C declares:
      *
      *     TRAN-CAT-BAL    from app/cpy/CVTRA01Y.cpy  (unmodified COPY)
      *     DIS-INT-RATE    from app/cpy/CVTRA02Y.cpy  (unmodified COPY)
      *     WS-MONTHLY-INT  PIC S9(09)V99, as in CBACT04C WORKING-STORAGE
      *
      * and it executes the arithmetic statement *extracted verbatim*
      * from app/cbl/CBACT04C.cbl at build time into
      * migration/cobol/generated/CMPINT.cpy (see build.sh). The
      * computation itself is therefore legacy source text, not a
      * transcription of it.
      *
      * Everything else in 1300-COMPUTE-INTEREST (ADD to WS-TOTAL-INT,
      * PERFORM 1300-B-WRITE-TX) is VSAM/file I/O around the target
      * computation and is not part of the migrated symbol.
      *
      * stdin/stdout contract: migration/CONTRACT.md
      *   in  : <balance>|<rate>   signed fixed width, e.g.
      *                            -000000123.45|+0012.50
      *   out : <input><TAB><monthly interest>
      *         where the result is WS-MONTHLY-INT rendered at the
      *         scale COBOL stores it: sign + 9 integer digits + '.' +
      *         2 decimal digits.
      ******************************************************************
       IDENTIFICATION DIVISION.
       PROGRAM-ID.    INTORCL.
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT IN-FILE ASSIGN TO KEYBOARD
                  ORGANIZATION IS LINE SEQUENTIAL
                  FILE STATUS  IS IN-STATUS.
       DATA DIVISION.
       FILE SECTION.
       FD  IN-FILE.
       01  IN-REC                        PIC X(64).

       WORKING-STORAGE SECTION.
      * Legacy record layouts, copied unmodified from the application.
       COPY CVTRA01Y.
       COPY CVTRA02Y.

      * Same declaration as CBACT04C WORKING-STORAGE.
       01  WS-MISC-VARS.
           05 WS-MONTHLY-INT             PIC S9(09)V99.

       01  IN-STATUS                     PIC X(02).
       01  WS-EOF                        PIC X VALUE 'N'.
       01  WS-TAB                        PIC X VALUE X'09'.

       01  WS-LINE                       PIC X(64).
       01  WS-LINE-R REDEFINES WS-LINE.
           05 IN-TEXT                    PIC X(22).
           05 FILLER REDEFINES IN-TEXT.
              10 IN-BAL-SIGN             PIC X.
              10 IN-BAL-INT              PIC 9(09).
              10 IN-BAL-DOT              PIC X.
              10 IN-BAL-DEC              PIC 9(02).
              10 IN-SEP                  PIC X.
              10 IN-RATE-SIGN            PIC X.
              10 IN-RATE-INT             PIC 9(04).
              10 IN-RATE-DOT             PIC X.
              10 IN-RATE-DEC             PIC 9(02).
           05 FILLER                     PIC X(42).

       01  WS-BAL-DIGITS.
           05 WS-BAL-INT                 PIC 9(09).
           05 WS-BAL-DEC                 PIC 9(02).
       01  WS-BAL-UNSIGNED REDEFINES WS-BAL-DIGITS
                                         PIC 9(09)V99.

       01  WS-RATE-DIGITS.
           05 WS-RATE-INT                PIC 9(04).
           05 WS-RATE-DEC                PIC 9(02).
       01  WS-RATE-UNSIGNED REDEFINES WS-RATE-DIGITS
                                         PIC 9(04)V99.

       01  WS-OUT-SIGN                   PIC X.
       01  WS-OUT-MAG                    PIC 9(09).99.

       PROCEDURE DIVISION.
       0000-MAIN.
           OPEN INPUT IN-FILE
           IF IN-STATUS NOT = '00'
              DISPLAY 'CANNOT OPEN STDIN, STATUS ' IN-STATUS
                 UPON SYSERR
              MOVE 8 TO RETURN-CODE
              GOBACK
           END-IF

           PERFORM UNTIL WS-EOF = 'Y'
              MOVE SPACES TO IN-REC
              READ IN-FILE
                 AT END
                    MOVE 'Y' TO WS-EOF
                 NOT AT END
                    MOVE IN-REC TO WS-LINE
                    PERFORM 1000-PROCESS-LINE
              END-READ
           END-PERFORM

           CLOSE IN-FILE
           MOVE 0 TO RETURN-CODE
           GOBACK.

       1000-PROCESS-LINE.
           PERFORM 1100-LOAD-OPERANDS
           PERFORM 1300-COMPUTE-INTEREST
           PERFORM 1900-EMIT
           EXIT.

      * Populate the legacy operands from the input line. Only the
      * digits and the sign are read; the scale is the one the PICTURE
      * clauses in the copybooks already fix.
       1100-LOAD-OPERANDS.
           MOVE IN-BAL-INT   TO WS-BAL-INT
           MOVE IN-BAL-DEC   TO WS-BAL-DEC
           IF IN-BAL-SIGN = '-'
              COMPUTE TRAN-CAT-BAL = 0 - WS-BAL-UNSIGNED
           ELSE
              MOVE WS-BAL-UNSIGNED TO TRAN-CAT-BAL
           END-IF

           MOVE IN-RATE-INT  TO WS-RATE-INT
           MOVE IN-RATE-DEC  TO WS-RATE-DEC
           IF IN-RATE-SIGN = '-'
              COMPUTE DIS-INT-RATE = 0 - WS-RATE-UNSIGNED
           ELSE
              MOVE WS-RATE-UNSIGNED TO DIS-INT-RATE
           END-IF
           EXIT.

      * The target symbol. The COMPUTE below is extracted verbatim from
      * app/cbl/CBACT04C.cbl at build time; it is not retyped here.
       1300-COMPUTE-INTEREST.
           COPY CMPINT.
           EXIT.

       1900-EMIT.
           IF WS-MONTHLY-INT < 0
              MOVE '-' TO WS-OUT-SIGN
           ELSE
              MOVE '+' TO WS-OUT-SIGN
           END-IF
           MOVE WS-MONTHLY-INT TO WS-OUT-MAG
           DISPLAY IN-TEXT WS-TAB WS-OUT-SIGN WS-OUT-MAG UPON SYSOUT
           EXIT.
