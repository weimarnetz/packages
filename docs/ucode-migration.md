# ffwizard nach ucode – Planung

Stand: 2026-12-05 · Status: Schritte 1–5 umgesetzt, Ausrollen offen

## Ziel

Die ffwizard-Engine, `ipsystem.sh` und die ffwizard-Module ziehen von Shell
nach ucode um. Damit fallen jshn, awk, `seq` und `ipcalc.sh` weg, und
Änderungen werden atomar angewendet: Entweder klappen alle Module, oder alles
wird zurückgenommen. Vorbild ist Freifunk Berlin (`falter-wizard-backend`,
`falter-ucode`, Branch `epoch_firstboot` von pmelange/falter-packages).

Bereits erledigt und live: owm-Exporter und Registrator (beide ucode, gemeinsames
`weimarnetz.http`).

## Grundentscheidungen

| # | Entscheidung | Begründung |
|---|---|---|
| 1 | Wir übernehmen Berlins Aufbau: ein Runner lädt `NN_name.uc`-Module mit `process(ctx)` auf einem gemeinsamen uci-Cursor. Bei einem Fehler folgt `revert()`, und ffwizard bricht ab, ohne Shell-Module und ohne `reload_config`. Sonst kommt ein einziges `commit()`, dann die Services. Die Services stehen als optionales `services(ctx)` im selben Modul, nicht wie bei Berlin in einem eigenen Verzeichnis. | Bewährt und atomar. Zusammengehöriges bleibt in einer Datei. |
| 2 | Kein `runbefore`-Guard und keine config.json | Bei uns hängt alles an der Knotennummer. ffwizard läuft bei jeder Änderung an `ffwizard` erneut, und die Eingabe ist UCI. |
| 3 | Module liegen in `/usr/share/ucode/weimarnetz/ffwizard/`. `/usr/lib/ffwizard.d/*.sh` läuft nur noch als Legacy-Schritt **nach** Commit und Services (mit Schritt 4 entfallen). | Wenn `.uc` und `.sh` gemischt nach Nummer laufen, braucht es einen Commit vor jedem Shell-Modul, und das atomare Revert geht verloren. fastd (40) und dhcp (60) hängen nicht voneinander ab. |
| 4 | Zuerst 1:1 portieren, abgesichert durch einen Golden-Test. Fehlerkorrekturen kommen danach als eigene Commits mit erklärtem Diff. | Wir können Verhaltensänderungen gezielt prüfen |
| 5 | **IPv6 wird nicht portiert.** `settings.ipv6`, `ipv6prefix`/`ip6prefix`, DHCPv6 und RA auf vap/ether/roam entfallen. | Der gesamte IPv6-Teil hängt künftig am Babel-Modul (siehe [babel.md](babel.md)). Der alte Default-Präfix passt nicht zum neuen Adressplan, und `ula_prefix` wurde wegen eines Fehlers ohnehin nie gesetzt. |
| 6 | Die alten Migrationen `12-migrate-system` und `19-migrate-meshwizard` streichen wir ersatzlos. | Upgrades von so alten Ständen gibt es nicht mehr. Im Zweifel muss der Knoten neu eingerichtet werden. |
| 7 | Shell-Module aus anderen Paketen (`40-fastd.sh`, `40-metrics.sh`) laufen weiter, bis sie selbst portiert sind. | Wir müssen nicht alle Pakete gleichzeitig umstellen |

## Schritte

Jeder Schritt ist ein eigener PR.

1. **`weimarnetz.ipsystem`** *(erledigt)*
   - `node2nets(n)` wird eine reine Funktion und gibt ein Objekt zurück. Dazu kommen CIDR-Helfer (`netmask`, `network`, `prefix`).
   - `ipsystem.sh` entfällt. `60-dhcp.sh` nutzt `$nodedata` von der Engine, `vpnwatchdog` braucht nur jshn.
   - Test: Für alle Nummern von 2 bis 1020 muss die Ausgabe der alten Shell-Version mit der ucode-Version übereinstimmen.
2. **Engine-Gerüst** *(erledigt: Engine, `ffwizard-legacy.sh`, Tests `engine.sh` und `modules.sh`)*
   - `/usr/sbin/ffwizard` wird ucode. Es baut den Kontext `{ nodenumber, random, nets, community, profile }`.
   - Zufallsnummer und md5-Hack übernehmen wir 1:1.
   - Ablauf: Module, Commit, Services, Legacy-`.sh` (mit `nodedata`, `nodenumber`, `community` und `randomnode` in der Umgebung), zum Schluss `reload_config`.
   - Golden-Test-Harness in Containern für 24.10 und 25.12: Feste Eingabe-Configs (Profile, Mesh/VAP/Roaming an und aus) laufen durch die alte und die neue Engine. Danach vergleichen wir `uci export` für network, wireless, dhcp, olsrd und system.
3. **Module portieren**, in dieser Reihenfolge:
   - `10_system` *(erledigt)*
   - `60_dhcp` *(erledigt)*
   - `30_olsrd`: 31 wird zum reinen Service-Schritt, olsrd6 bleibt aus. *(erledigt)*
   - `20_network`: wifi, iwinfo, `wifi config`. *(erledigt; `wireless` wird vor `wifi config` committet, ein Revert stellt die alten Radios also nicht wieder her)*

   Dienstaktionen (olsrd enable/restart, cron, sysctl) wandern in `services(ctx)` des jeweiligen Moduls.
4. **Externe Module** in ihren Paketen portieren: zuerst `40-metrics`, dann `40-fastd`. Danach braucht kein Modul mehr jshn und `nodedata`, und der Legacy-Schritt kann weg. *(erledigt: `40_metrics.uc` und `40_fastd.uc` liegen in ihren Paketen, `ffwizard-legacy.sh` ist entfernt)*
5. **uci-defaults aufräumen** und ausrollen. Danach kommt Babel als erstes natives Modul. *(erledigt bis auf das Ausrollen)*
   - `12-migrate-system` und `19-migrate-meshwizard` sind gestrichen.
   - `10-ffwizard-defaults` setzt `block_wan_port` statt des ungenutzten `blockWanPort` und entfernt `blockWanPort`, `ipv6` und `ipv6prefix`.
   - ffwizard 3.0.0; fastd und metrics verlangen `weimarnetz-ffwizard (>=3.0.0)`.

## Bekannte Fehler im Shell-Code

Diese Fehler korrigieren wir nach dem 1:1-Port, oder sie fallen durch Entscheidung 5 weg.

- `60-dhcp.sh` `setup_dhcpbase`: Bei `config_get ffwizard $cfg olsr_mesh` sind die Argumente vertauscht. `addnhosts` hängt deshalb an einer Variable, die aus einem anderen Modul übrig ist. *(behoben: olsr-Hosts, sobald irgendein aktiver ether-/wifi-Abschnitt Mesh hat)*
- `60-dhcp.sh` `setup_roaming_dhcp` wird ohne `ipv6` aufgerufen. *(entfällt durch Entscheidung 5)*
- `20-network.sh`: `ip6prefix` wird aus der falschen Section gelesen, und der Name passt nicht zu den Defaults. *(entfällt durch Entscheidung 5)*
- `30-olsrd.ipv4.sh` `setup_ether` prüft `$device`, eine Variable, die aus `20-network` übrig ist. *(entfernt, die Prüfung griff nie)*
- `30-olsrd.ipv4.sh` legt die Plugins in Verzeichnis-Reihenfolge an. *(jetzt sortiert, nur `/usr/lib`)*
- `20-network.sh`: `bat_mesh` wird nie gesetzt, es gibt einen Tippfehler `{cfg}` und eine Verwechslung von `ffWizardDevice` und `ffwizardDevice`. *(fällt mit dem Port weg)*
- `20-network.sh`: Bei unbekanntem Band (z. B. `6g`) werden `channel` und `htmode` gelöscht, das Radio wird trotzdem eingeschaltet.
- `20-network.sh`: SSIDs werden nach 32 Zeichen abgeschnitten. Bei langem `ap_ssid` im Profil fällt dabei die Knotennummer weg.
- `20-network.sh`: Das 11s-Netz heißt `<Abschnitt>_11s`, IP und olsrd nutzen `radio<idx>_11s`. Das passt nur, solange der ffwizard-Abschnitt `radio<idx>` heißt.
- Die Zufallsnummer wird nach dem md5-Hack nach `ffwizard` committet und löst vermutlich einen zweiten Lauf aus.
- `10-system.sh`: busybox `tr` kennt `[:upper:]` nicht und ersetzt stattdessen u→l und p→w. Automatisch erzeugte Hostnamen heißen deshalb `ffWeimar-…`, `ffCamblrg-…` und `ffMelsebach-…`. Das betrifft nur neue Knoten und Knoten mit Zufallsnamen, bestehende Namen werden nie neu erzeugt. *(behoben: Der Community-Name wird unverändert übernommen, also `ffWeimar`, `ffCamburg`, `ffMeusebach`.)*
- `10-system.sh`: Ändert sich die Knotennummer, behält der Knoten seinen alten Hostnamen, z. B. `ffWeimar-42` als Knoten 43. Neu erzeugt wird der Name nur aus `OpenWrt`, `LEDE`, einem leeren Namen oder einem Zufallsnamen.
- `10-system.sh` hängt bei jedem Lauf Werte an `/etc/sysctl.conf` an. Besser ist eine eigene Datei in `/etc/sysctl.d/`.

- `40-fastd.sh` legt immer ein olsrd-Interface `fastd` an, auch ohne jedes Mesh, wenn olsrd gestoppt wird.

- `10-ffwizard-defaults.sh` schreibt `block_wan_port` nach `blockWanPort`, das niemand liest. *(behoben)*

- `31-olsrd.ipv6.sh` stoppt olsrd6 bei jedem Lauf, auch wenn es nicht läuft. procd meldet dann `Command failed: Not found`. *(behoben: nur wenn olsrd6 aktiviert ist)*

## Nicht im Umfang

init.d-Skripte, hotplug, rc.local.d, `console.sh`, `vpnwatchdog`, `report_crash`
und `reset_deaf_phys.sh` bleiben vorerst Shell.
