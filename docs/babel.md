# Babel parallel zu OLSR – Planung

Stand: 2026-11-30 · Status: Entwurf

## Ziel

Wir wollen mittelfristig von OLSR auf Babel wechseln. Im ersten Schritt läuft
Babel **parallel** zu OLSR, ohne den bestehenden Betrieb zu stören:

- **OLSR** routet weiterhin IPv4: Internet, Services, Hostnamen, Monitoring.
- **Babel** routet IPv6, und zunächst nur **netzintern**.

So sammeln wir Betriebserfahrung mit Babel, bevor wir IPv4 umstellen. Nach
unserem Kenntnisstand macht Freifunk Berlin es ähnlich (noch zu verifizieren).

## Grundentscheidungen

| # | Entscheidung | Begründung |
|---|---|---|
| 1 | Babel nur für IPv6, OLSR bleibt für IPv4 | Jeder Daemon hat seine eigene Adressfamilie, also keine Konflikte bei Routing-Tabellen und `ip rule`s |
| 2 | Zunächst nur ULA, kein Internet über IPv6 | Wir brauchen keinen öffentlichen Upstream und keine Tunnel-Infrastruktur; Clients bevorzugen für Internetziele weiter IPv4 |
| 3 | Kein `::/0` im Babel-Netz | Clients versuchen nicht, Internetziele per IPv6 zu erreichen, also kein Happy-Eyeballs-Timeout |
| 4 | Babel wird nur konfiguriert, wenn es installiert ist | Siehe [eigener Abschnitt](#nur-konfigurieren-wenn-installiert) |
| 5 | Umsetzung erst nach der ucode-Migration von ipsystem und Engine, Babel ist das erste native ucode-Modul | Sonst schreiben wir alles zweimal |

## Adressplan

Ein ULA-/48 für das ganze Netz (Global ID einmalig zufällig erzeugen,
RFC 4193). Jeder Knoten bekommt ein **/60**, die Knotennummer steht **hexadezimal**
in drei Nibbles:

```
fdxx:xxxx:xxxx:NNNs::/64
               │││└─ Subnetz 0–f
               └┴┴── Knotennummer, 3 Hex-Stellen (0x000–0xfff)
```

- Ein /48 reicht nicht für ein /56 pro Knoten (nur 256 Knoten). Der Registrator
  vergibt aber Nummern von 2 bis 1000.
- Hex statt Dezimal: Drei Dezimalziffern reichen nur bis 999. Hex hat Platz bis 4095.
- Am Nibble ausgerichtet, also auch für Reverse-DNS geeignet.

Vorschlag für die Subnetze (vorläufig):

| s | Verwendung |
|---|---|
| 0 | WLAN (AP / VAP) |
| 1 | LAN |
| 2 | Roaming (siehe offene Fragen) |
| 3–e | Reserve |
| f | Knotenadresse, `…:NNNf::1/128` auf Loopback (SSH, Monitoring) |

Beispiel Knoten 52 (`0x034`): `fdxx:xxxx:xxxx:0340::/60`, mit dem WLAN in
`…:0340::/64`, dem LAN in `…:0341::/64` und der Knotenadresse `…:034f::1`.

Mesh-Interfaces (11s, fastd, Wireguard) bekommen **keine** Präfixe. Babel kommt
mit Link-local aus.

Die Felder werden in `ipsystem` aus der Knotennummer berechnet
(`node2nets6`, im Modul als `ctx.nets6`). Am Registrator ändert sich nichts.
Das ULA-/48 steht im Community-Profil (`profile_<Community>`) als Option
`ula_prefix`. Ohne die Option gibt es keine v6-Netze.

Zum Testen nutzen alle Profile `fd10:63::/48` (angelehnt an `10.63.0.0/16`).
Das widerspricht RFC 4193, weil die Global ID nicht zufällig ist, und ist in
icvpn-meta (Stand 2025-01) nicht belegt. Für den Echtbetrieb entscheiden wir neu.

## Routing

Die babeld-Konfiguration, wie sie das Modul `35_babel` erzeugt (fastd/Wireguard folgen
in Schritt 3):

```
# Mesh-Interfaces aus der ffwizard-Konfiguration, als Gerätenamen
interface mesh<idx>     type wireless
interface <lan-mesh>    type wired
interface <fastd/wg>    type tunnel

# nur das eigene /60 ankündigen
redistribute ip fdxx:xxxx:xxxx:NNN0::/60 eq 60 allow
redistribute local deny
redistribute deny

# nur Routen aus dem eigenen ULA-/48 annehmen, keine Default-Route
in ip ::/0 eq 0 deny
in ip fdxx:xxxx:xxxx::/48 ge 48 allow
in deny
```

Außerdem gilt:

- **Gerätenamen statt logischer Namen:** Das init-Skript von babeld löst
  logische Namen nur beim Start auf. Das WLAN kommt aber oft später hoch.
  Deshalb setzt das Modul auf dem 11s-Interface den festen `ifname`
  `mesh<idx>`, solange babeld installiert ist. babeld nimmt Geräte auch dann
  noch auf, wenn sie erst später erscheinen.
- **`unreachable`-Route für das eigene /60** über netifd (`route6`,
  `type unreachable`). Babel kündigt sie an. Pakete an unbenutzte Subnetze
  enden dann lokal und kreisen nicht im Mesh.
- **Keine Redistribution zwischen OLSR und Babel**, in keine Richtung.
- **VPN-Server** müssen ebenfalls babeld sprechen (ohne `::/0`). Sonst sind
  Inseln, die nur über VPN verbunden sind, per IPv6 nicht erreichbar. Das liegt
  außerhalb dieses Repos.

## Client-Netze

- Router-Advertisements mit **Router-Lifetime 0**, also keine Default-Route für Clients.
- Das ULA-/48 als **Route Information Option** (RFC 4191) ankündigen, damit
  Clients die anderen Knoten erreichen.
- odhcpd setzt die Lifetime 0, wenn der Router keine v6-Default-Route hat.
  Ob und wie odhcpd die RIO mitschickt, ist noch zu prüfen.
- Optional: AAAA-Einträge für die internen Hostnamen.

## Firewall

Die Umstellung von iptables auf fw4 steht noch aus. Damit sie nicht
schwieriger wird, ändern wir für Babel so wenig wie möglich an der Firewall.

- UDP 6696 (Babel) in den Mesh-Zonen erlauben.
- IPv6-Forwarding zwischen Mesh- und Client-Zonen.
- DSCP CS6 für Babel, analog zu OLSR (Port 698). Dabei gleich
  `00-dscp-olsr` von iptables auf nftables/fw4 umstellen.

## Nur konfigurieren, wenn installiert

Ob babeld installiert ist, entscheidet, ob es konfiguriert wird. Es gibt
**keine harte Paketabhängigkeit** von weimarnetz-ffwizard auf babeld.

- **Erkennung:** Das Babel-Modul prüft, ob babeld vorhanden ist
  (`/usr/sbin/babeld` bzw. `/etc/init.d/babeld`). Fehlt es, bricht das Modul
  sofort ab und ändert nichts.
- **Umfang:** Am Babel-Modul hängt der **gesamte IPv6-Teil**, also v6-Subnetze,
  RA, `unreachable`-Route, Firewall-Regeln und DSCP. Ohne babeld bleibt ein
  Knoten exakt so, wie er heute ist.
- **Andere Pakete:** `40-fastd.sh` (und künftig Wireguard) tragen ihr
  Interface nur dann bei babeld ein, wenn babeld installiert ist. Der
  metrics-exporter fragt das ubus-Objekt `babeld` nur ab, wenn es existiert.
- **Images:** babeld und luci-app-babeld kommen über die Paketauswahl ins Image
  (z. B. ein eigenes Meta-Paket oder ein Image-Profil), nicht über eine
  Abhängigkeit.
- **Entfernen:** Wird babeld deinstalliert, räumt der nächste ffwizard-Lauf die
  v6-Konfiguration wieder ab.
- **Später auch für OLSR:** Dieselbe Regel sollte auch für olsrd gelten. Dann
  heißt „OLSR abschalten“ am Ende nur noch „Paket weglassen“.

Offen ist, ob es zusätzlich einen Schalter wie `ffwizard.babel.enabled` geben
soll, um Babel auf einzelnen Knoten trotz Installation abzuschalten.

## Tooling

| Bereich | Heute (OLSR) | Mit Babel |
|---|---|---|
| LuCI-Übersicht | olsrinfo / luci-app-olsr | `luci-app-babeld` (Neighbours, Routes, XRoutes über ubus `babeld`) |
| LuCI-Einstellungen | `olsr_mesh` pro Interface | neutrales `mesh`, Migration der bestehenden Werte |
| Metrics | `weimarnetz_olsr_links` | zusätzlich Babel-Neighbours aus ubus `babeld` |
| OWM | OLSR-Links | später; vorher klären, ob die OWM-API Babel-Links annimmt |
| Statusseite | OLSR-Verbindungen | Abschnitt für Babel |
| Services / Hostnamen | nameservice-Plugin | bleibt vorerst bei OLSR (siehe Ausblick) |

## Abhängigkeiten zur ucode-Migration

- **Phase 1, `ipsystem.uc`:** Die v6-Felder kommen in einem eigenen Commit dazu,
  sobald der Adressplan entschieden ist.
- **Phase 3, Engine:** Die Modulschnittstelle muss abbilden können, dass ein
  Mesh-Interface von mehreren Routing-Daemons genutzt wird. `olsr_mesh` wird
  durch ein neutrales `mesh` ersetzt.
- **Phase 4, uci-defaults:** Babel muss nicht darauf warten.

## Schritte

0. **Parallel und ohne Code:**
   - ULA-Global-ID festlegen und den Adressplan beschließen.
   - Laborversuch mit babeld, das auf 2–3 Knoten neben OLSR von Hand konfiguriert ist.
1. **`ipsystem.uc`:** v6-Felder ergänzen. *(erledigt)*
2. **Babel-Modul (ucode):** Erkennung, babeld-Konfiguration, `unreachable`-Route
   und Knotenadresse. Die Firewall bleibt unverändert, solange kein
   Default-Deny im Weg ist. *(erledigt)*
3. **Tunnel:** fastd/Wireguard eintragen, babeld auf den VPN-Servern einrichten.
4. **Client-Netze:** RA/RIO, optional AAAA.
5. **Tooling:** LuCI, Metrics, Statusseite.
6. **Testinsel:** einige Knoten im Realbetrieb, dann breiter ausrollen.

## Ausblick (nicht Teil dieser Stufe)

- **Öffentliches IPv6:**
  - Das Präfix `2001:bf7:1930::/44` aus dem /32 des Förderverein Freie Netzwerke
    ([Wiki](https://wireless.subsignal.org/index.php?title=IP-System#Gedanken_zu_IPv6))
    kommt als zusätzliches Präfix dazu.
  - Wir können es nur an einem Punkt ankündigen (In-Berlin). Die VPN-Server
    hängen deshalb per Tunnel daran und kündigen im Mesh `::/0` an.
  - Eingehender Traffic läuft immer über Berlin, das Routing ist also
    asymmetrisch. Stateful Firewalls gehören deshalb auf die Knoten.
- **IPv4 über Babel:**
  - babeld routet IPv4 auch über IPv6-Next-Hops (v4-via-v6, RFC 9229). Die
    Mesh-Interfaces brauchen dann keine v4-Adressen mehr. v4 bleibt nur für
    die Client-Netze nötig, angekündigt wird weiter das /26 pro Knoten.
  - Das ist der eigentliche Schritt, mit dem OLSR wegfallen kann.
  - Dabei routen OLSR und Babel dieselbe Adressfamilie. Wir brauchen dann
    entweder ein Konzept für das Policy-Routing (getrennte Tabellen,
    Reihenfolge der `ip rule`s, Default-Routen in eigenen Tabellen, keine
    Redistribution) oder wir stellen gebietsweise hart um.
- **IPv4 ganz abschalten?** Auf absehbare Zeit nicht. Clients ohne IPv4
  bräuchten NAT64/DNS64 auf den VPN-Servern und CLAT auf dem Endgerät. Android
  und Apple können das, viele andere Geräte (ältere Windows-Versionen, IoT)
  nicht. Möglich wäre später „IPv6-mostly“ (DHCP-Option 108, RFC 8925): Wer
  ohne v4 auskommt, verzichtet darauf, alle anderen bekommen weiter v4.
- **Ersatz für nameservice:** Hostnamen lassen sich aus der Knotennummer
  ableiten. Services könnten zentral gemeldet werden (Registrator/OWM).
- **OLSR abschalten:** gebietsweise, sobald alle Nachbarn Babel sprechen. Die
  Domain `.olsr` ist an mehreren Stellen fest verdrahtet (DHCP, owm).

## Offene Fragen

- Macht Freifunk Berlin es wirklich so (Babel nur für v6)? Welche Erfahrungen
  haben sie damit?
- **Roaming:** Wie verhält sich IPv6 im gemeinsamen Roaming-Netz? Wechselt das
  Präfix beim Roamen?
- Schickt odhcpd die RIO für das /48 mit, und wie konfigurieren wir das?
- Brauchen wir zusätzlich zur Installation einen Schalter pro Knoten?
- Gilt das /44 des Fördervereins noch, und wohin wird es geroutet?
