<p align="center">
  <img src="Resources/Tersivo.png" width="100" alt="Icona di Tersivo">
</p>

<h1 align="center">Tersivo</h1>
<p align="center">Manutenzione del Mac con anteprima e conferma.</p>
<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-252733">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138">
  <a href="LICENSE"><img alt="Licenza MIT" src="https://img.shields.io/badge/licenza-MIT-4258DD"></a>
</p>

Tersivo è un’app nativa in italiano per esaminare cache e log, disinstallare applicazioni e trovare file grandi. Funziona in locale, senza account, telemetria, servizi in background o dipendenze esterne.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/Panoramica-scura.png">
  <img src="docs/Panoramica.png" alt="Panoramica di Tersivo con scansione, CPU, memoria e disco">
</picture>

*Interfaccia SwiftUI con dati dimostrativi. [Tema chiaro](docs/Panoramica.png) · [Tema scuro](docs/Panoramica-scura.png)*

## Compilazione e installazione

Servono macOS 14 o successivo e Xcode con Swift 6, Swift Package Manager e gli strumenti da riga di comando selezionati. La build locale usa l’architettura del Mac.

```bash
git clone https://github.com/omaridrissii/Tersivo.git
cd Tersivo
swift test
./Scripts/build.sh
open dist/Tersivo.app
```

Per installare l’app, chiudila e trascina `dist/Tersivo.app` in **Applicazioni** nel Finder. Per modificare il codice apri `Package.swift` in Xcode. Lo script genera le diverse dimensioni dell’icona, assembla il bundle e verifica la firma locale ad hoc. Questa versione non dispone di firma Developer ID o notarizzazione Apple.

## Smart Scan 0.2.0

Premi **Avvia scansione**. Tersivo esamina in sequenza cache, log, file temporanei, Download, possibili residui e risorse del Mac. La scansione è in sola lettura e si può annullare. Se macOS nega l’accesso a una cartella, il riepilogo segnala la copertura parziale.

| Categoria | Ambito | Preselezione |
| --- | --- | --- |
| Cache delle app | `~/Library/Caches`, da 7 giorni | Solo file semplici `.cache`, `.tmp` o `.temp` |
| Cache di sistema | `/Library/Caches`, da 7 giorni, solo file di proprietà dell’utente | Mai |
| Registri | `~/Library/Logs`, da 30 giorni | Log semplici `.log` e `.log.gz` |
| File temporanei | Cartella temporanea privata dell’utente, da 7 giorni | File semplici `.tmp` e `.temp` |
| File grandi | `~/Downloads`, da 500 MB | Mai |
| Possibili residui | Preferenze `.plist` da 30 giorni senza app identificata | Mai |

Le età si riferiscono all’ultima modifica. I suggerimenti escludono file da 500 MB in su, doppi suffissi ambigui e percorsi con indicatori di dati sensibili. Queste regole si basano sui metadati e non garantiscono che un file sia superfluo. Chiudi le app interessate, verifica le voci e tieni presente che le cache possono richiedere nuovi download.

![Scansione in corso con dati dimostrativi](docs/Scansione.png)

### Scegli cosa spostare

1. **Confronta i totali.** In alto trovi la dimensione logica di tutti i candidati, anche quelli da verificare. In basso trovi solo il peso della selezione.
2. **Apri una categoria** per leggere percorsi, date e dimensioni. La lente mostra l’elemento nel Finder. Puoi cambiare ogni spunta. La casella della categoria rimuove la selezione o ripristina i suoi suggerimenti. Le voci manuali richiedono una scelta individuale.
3. **Solo suggeriti** annulla le modifiche alla selezione e ripristina i suggerimenti iniziali. **Deseleziona tutto** azzera la selezione.
4. **Pulisci ora è la conferma finale.** Un clic sposta nel Cestino gli elementi selezionati, anche nelle categorie richiuse. Tersivo ricontrolla i metadati e scarta gli elementi cambiati. Puoi consultare gli esiti in **Registro**.

![Riepilogo con totale e selezione di esempio](docs/Riepilogo.png)

Il risultato finale somma solo gli elementi effettivamente spostati. Puoi recuperarli dal Finder finché non svuoti il Cestino. Tersivo non lo svuota. Lo spazio fisico disponibile può differire dalla stima per effetto di compressione, file sparsi e blocchi APFS condivisi.

### Risorse e strumenti manuali

- **Stato del Mac** mostra CPU, RAM stimata, spazio disponibile e batteria, se presente. Campiona CPU e RAM ogni 3 secondi a vista attiva dopo la lettura iniziale. Aggiorna disco e batteria ogni 15 secondi al massimo. Il riepilogo riporta CPU e RAM rilevate durante la scansione.
- **File grandi** permette di esaminare un’altra sottocartella personale con soglia da 100 MB a 5 GB. Esclude Libreria e Applicazioni dell’utente e il contenuto dei pacchetti. Nelle cartelle sincronizzate una modifica può propagarsi ad altri dispositivi.
- **Applicazioni** cerca bundle visibili in `/Applications` e `~/Applications`, incluse le sottocartelle immediate. Blocca app Apple riconosciute, app in uso, Tersivo, identificativi non validi o duplicati rilevati.

I due strumenti manuali partono con la selezione vuota e richiedono una conferma separata. Ogni radice di scansione si ferma dopo 250.000 elementi esaminati o 5.000 risultati. Un avviso indica i risultati parziali. La disinstallazione esamina al massimo 400.000 voci e 128 livelli per pacchetto o cartella. I limiti possono escludere app molto grandi.

### Prima di disinstallare

Seleziona **Esamina**, poi spunta l’app. I residui sono facoltativi. Tersivo cerca corrispondenze esatte dell’identificativo in `Caches`, `Logs`, `Preferences`, `Saved Application State` e `Application Support` nella Libreria utente. Una corrispondenza è un indizio. **Le cartelle selezionate si spostano interamente e possono contenere dati personali o progetti.** Controllale nel Finder e conserva una copia dei documenti importanti.

Se il produttore offre un programma di disinstallazione, usalo per estensioni, servizi e altri componenti speciali. Tersivo non elimina automaticamente preferenze apparentemente orfane, componenti di sistema, contenitori di gruppo o portachiavi. La ricerca può omettere percorsi inaccessibili, identificativi diversi o copie in altre posizioni.

### Permessi e privacy

Inizia con i permessi ordinari. Se una cartella è inaccessibile, consulta **Permessi** per aprire le impostazioni di macOS. L’accesso completo al disco è facoltativo e concede privilegi ampi. Tersivo non tenta di elevare i privilegi né svuota il Cestino.

Il registro locale `~/Library/Application Support/Tersivo/Operations.jsonl` contiene data, percorsi completi, conferme ed esiti. Il file si aggiorna in append, senza rotazione automatica. La vista legge al massimo le ultime 500 voci nei 512 KiB finali. Evita di pubblicarlo. Se il registro non è scrivibile, gli spostamenti si fermano.

## Progetto

- [Analisi clean-room, fonti e criteri di sicurezza](docs/Analisi.md)
- [Struttura del codice e guida ai contributi](CONTRIBUTING.md)
- [Origine dell’icona e prompt](docs/Icona.md)
- [Licenza MIT](LICENSE)
