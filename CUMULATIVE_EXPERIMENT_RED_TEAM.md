# Red-team verification of cumulative surveillance experiment (December 15, 2026)

Independently reopened archived raw source and both experimental CSVs from run 49593779451 artifact 16905672603 and run 49693079764 artifact 16951431773. Verified raw CDC, local aggregate, baseline panel, both alternative panels and revision ledger SHA256 against manifests. No live-source refetch used. Source archive contains provisional records, not case line lists.

Eight CDC series, same 100-week panel: 2025 MMWR weeks 1–53 and 2026 weeks 1–47. SD and LA unchanged. No duplicate jurisdiction/year/week rows. All m3 blanks within this period carry '-' flag. No positive m1 values with a flag. Totals independently calculated from raw rows and candidate panels:
|Jurisdiction|m1 sum|positive increments|debt-adjusted|sum of last m3 per year|
|---|---:|---:|---:|---:|
|Illinois|2|266|263|263|
|Georgia|1|108|107|107|
|Massachusetts|6|141|111|111|
|New Jersey|5|55|55|55|
|Ohio|31|69|69|69|
|NYC|366|611|611|611|
|Colorado|30|73|73|72|
|NY|87|88|88|88|
|Total|528|1411|1377|1376|

Colorado discrepancy of one is unpaid revision debt at end of 2025; debt resets by MMWR year. Debt method is a deliberately experimental, causal-in-row-order proxy, not a certified incidence reconstruction. Positive-increment method double-counts reversals: Massachusetts 2026 weeks 12,13,14 m3=31,1,32, with m1 '-' on all three. Positive-increment proxy registers +31 at week14, debt-adjusted registers +1. Neither proves that one or 31 cases occurred that week. Do not call 1,377 additional cases: it is aggregate proxy volume across eight jurisdictions over two reporting years. 1,376 is sum of end-of-window provisional YTD values, not verified distinct persons or final incidence.

Georgia 2026 weeks 41,42 m1 blank flagged '-', m3=18 then 27. Illinois weeks 43,44 m1 blank flagged '-', m3=40 then 46. These are actual recorded source changes. CDC explains current-week column requires case reported in and assigned to that MMWR week; late reports enter cumulative counts instead. Cumulative totals can rise/fall due to revisions; successive weekly values cannot reconstruct total. See https://data.cdc.gov/NNDSS/NNDSS-Weekly-Data/x9gk-5huc and https://www.cdc.gov/nndss/infectious-disease/index.html and CDC readers' guide https://cdc.gov/nndss/docs/Readers-Guide-WONDER-Tables-20210421-508.pdf . Independent live row API verification not completed. Archived bytes are internally verified only.

Decision: preserve m1 and signed m3 delta independently; use both proxies only in matched retrospective experiment. No causal incidence claim, no validated nowcast or promotion. Check artifact results before interpreting; retain Nov1 spike in primary metrics; compare against reference local baselines. A stronger prospective assessment must use actual archived release vintages, availability dates, and true target definition. No Philadelphia or production change.
