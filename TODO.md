Nächster Sprint — grober Anriss
Vorschlag Slug: structured-control.

Ziel: Assembly-Branching raus, strukturierter Kontrollfluss rein — der Umbau aus deiner Idee.

Kern: _label, _brz, _brlz, der Lbl-Wertetyp, die Label-Tabelle und der Instruction Pointer entfallen. Ein Makro-Rumpf wird eine Sequenz statt eines adressierbaren Arrays. Neu: _whilez/_whilelz.

Vier Entscheidungen, die der volle Plan treffen muss — sie formen alles andere:

Bedingung als Makro oder als Key (ich rate klar zum Makro, sonst muss jeder Aufruf das Re-Evaluieren selbst threaden)
Polarität/Namen (while zero liest invers; _whilenz wäre ehrlicher)
_ifz mitnehmen oder if als Einmal-Schleife kodieren
Ersatz für nicht-lokale Sprünge — break/return/Unwind-Hook fallen sonst ersatzlos weg
Mitgeschleppte Arbeit: 7 Korpus-Fälle sind labelspezifisch, dazu Bool-Primitive, alle Vergleichs-Makros, AND_M/OR_M, WHILE_M, IFELSE_M, konzept §6.x und Spec §6.4.

Was es aufschließt: ohne Vorwärtssprünge darf Segmentierung lazy werden — damit fällt die Zirkularität, an der die Delimiter-Tabelle (_delim { }) und mehrzeilige Blöcke hängen. Das bleibt aber ein zweiter Schritt, nicht Teil dieses Sprints.

Bewusst draußen: Listen-Konsum und Strings (0022), strikte Listen-Syntax (0016), der Rest von Quirk 3 (0023).

Branch und AGENTS.md habe ich noch nicht angefasst — Current sprint zeigt weiter auf patterns-inline. Sag Bescheid, ob der Slug passt, dann lege ich Branch an und ziehe den Pointer um; den vollen Sprint-Plan machen wir laut deiner Ansage später.