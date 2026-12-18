<p align="center">
  <img src="Resources/AppIcon.png" width="140" alt="WAYD App Icon"/>
</p>

# WAYD (What Are You Doing) - macOS

WAYD è un'applicazione nativa per macOS che vive nella barra dei menu e ti aiuta a monitorare la tua produttività chiedendoti periodicamente *"Cosa stai facendo?"*.

L'applicazione salva tutto lo storico delle tue risposte in un semplice file CSV locale in modo compatibile con gli standard di analisi dei dati.

---

## 📸 Schermate

<p align="center">
  <img src="Screenshot/menu_bar_status.png" width="360" alt="Menu Barra di Stato e Orario Lavorativo"/>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="Screenshot/daily_summary_log.png" width="480" alt="Registro Attività con Riepilogo Giornaliero a Colori"/>
</p>

---

## 🌟 Funzionalità

* **Icona e Info nella Barra dei Menu**: Mostra l'icona di un orologio e l'ultimo log inserito direttamente nella barra in alto.
* **Prompt di Inserimento Nativo**: Una finestra popup SwiftUI pulita ed elegante che appare in primo piano per chiederti cosa stai facendo.
  * **Autocompletamento in linea (Type-Ahead)**: Man mano che scrivi nel campo, l'app autocompleta il testo suggerendo l'attività passata più rilevante ed evidenziando la parte completata.
  * **Navigazione da tastiera avanzata**: Bastano le prime lettere: i suggerimenti compaiono sotto il campo e con le frecce ⬆️/⬇️ scegli quello giusto (evidenziato in azzurro). Premendo `Invio`, l'app salva il suggerimento evidenziato (di default il primo).
* **Inserimento veloce**:
  * **"Continuo"**: se stai ancora facendo la stessa cosa, premi `Invio` a campo vuoto o `⌘↩` per registrare di nuovo l'ultima attività.
  * **Voci rapide**: a destra del prompt trovi le voci che usi di più (frequenza e uso recente), selezionabili con un clic o con `⌘1`…`⌘6`. Con il clic destro puoi **fissare** le voci che vuoi avere sempre a portata (es. "Lettura mail", "Compilazione agenda").
  * **Suggerimenti per cliente**: scrivendo il tag di un cliente (es. `#clienteX`) i suggerimenti diventano le attività già fatte per quel cliente, così scegli con le frecce cosa stai facendo.
* **Rilevamento assenze**: se al momento del prompt sei lontano dal Mac (schermo bloccato, Mac in stop o nessuna attività da 10 minuti) WAYD non ti interrompe. Al rientro ti chiede una sola volta *"Cosa hai fatto mentre eri via?"*, con l'intervallo di tempo e la durata che verrà conteggiata (arrotondata alla frequenza dei prompt). Se eri in pausa basta premere **"Ero in pausa"**.
* **Prompt allineati all'orologio**: le domande arrivano a orari regolari (es. :00 e :30 con frequenza 30 minuti), anche dopo lo stop del Mac.
* **Tag**: scrivi `#progetto` o `#cliente` nell'attività (es. `#clienteX Riunione`) e il riepilogo giornaliero mostra anche il totale per ogni tag.
* **Registro Log Completo con Riepilogo Giornaliero**:
  * **Riepilogo giornaliero a inizio giorno**: Box riassuntivo colorato con tempo totale della giornata e ripartizione per attività con badge grafici ed evidenziazione a colori.
  * Visualizzazione di tutta la cronologia raggruppata per data.
  * **Ricerca libera** (filtro testuale case-insensitive).
  * **Filtro per data ad intervallo**: Possibilità di filtrare i log inserendo un range preciso di date o selezionando preset rapidi ("Questa settimana", "Questo mese", "Mese scorso").
  * Possibilità di **modificare** o **eliminare** qualsiasi attività passata, con le icone a destra di ogni voce o con il clic destro.
* **Orario di Lavoro & Straordinario Serale**:
  * **Orario lavorativo personalizzabile**: Imposta l'orario di attività (es. 09:00 – 18:00, giorni feriali o tutti i giorni). Fuori orario l'app va in pausa automatica con icona luna 🌙.
  * **Modalità Straordinario (Overtime temporaneo)**: Se lavori la sera, puoi riattivare il monitoraggio per 1 ora, 2 ore o fino a mezzanotte direttamente dal menu.
  * **Nuova finestra Impostazioni (`⌘,`)**: Gestione comoda dell'orario lavorativo, dei giorni attivi e della frequenza dei prompt.
* **Aggiornamenti automatici**: WAYD controlla ogni giorno se su GitHub è uscita una nuova versione e si aggiorna con un clic (verificando l'integrità del file scaricato). Puoi controllare anche a mano con **"Controlla aggiornamenti..."** nel menu.
* **Configurazione e Timer**:
  * Possibilità di attivare/disattivare il prompt in qualsiasi momento dal menu.
  * Regolazione della frequenza del prompt (15 minuti, 30 minuti, 1 ora, 2 ore).
  * Voce **"Avvia al login"** per far partire WAYD automaticamente all'accensione del Mac.
  * Lo stato **"Prompt attivo"** viene ricordato anche dopo il riavvio dell'app.
  * Scorciatoie standard nelle finestre: `⌘W` chiude, `⌘Q` esce, `⌘C`/`⌘V`/`⌘A` nei campi di testo.
  * Voce **"Modifica ultima voce..."** nel menu principale per correggere l'ultimo log registrato al volo.

---

## 📂 Struttura del Log

Tutti i dati vengono salvati localmente nella tua cartella utente principale:
* Il registro completo: `~/WAYD_log.csv` (formato: `Data,Ora,"Attività",Minuti`)
  * `Minuti` è la frequenza del prompt attiva al momento dell'inserimento (15, 30, 60, 120) e indica quanto tempo conta quella voce nel riepilogo giornaliero. Le voci più vecchie senza questa colonna vengono conteggiate con la frequenza attuale.
* L'ultima attività inserita (usata anche per widget esterni o script): `~/.last_entry.txt`

---

## ⬇️ Download

Scarica l'ultima versione dalla pagina [Releases](https://github.com/mantovanellimatteo/WAYD/releases/latest): apri il file `WAYD-x.y.dmg` e trascina **WAYD** nella cartella **Applicazioni**. Funziona su macOS 14 o successivo, sia su Mac Apple Silicon che Intel. Dalla versione 2.2 in poi l'app si aggiorna da sola.

> ⚠️ L'app non è notarizzata da Apple, quindi al primo avvio macOS la bloccherà. Per aprirla vai in **Impostazioni di Sistema → Privacy e sicurezza**, scorri in basso e clicca **"Apri comunque"** accanto al messaggio su WAYD.

---

## 🛠️ Come Compilare e Avviare

### 1. Prerequisito (Xcode Command Line Tools)
Per compilare l'app, il tuo Mac deve disporre del compilatore Swift (`swiftc`). Se non lo hai ancora installato, apri il **Terminale** ed esegui il seguente comando:

```bash
xcode-select --install
```
Clicca su **Installa** e accetta i termini di servizio.

### 2. Compilazione
Clona o scarica questa cartella, entra nella directory del progetto nel Terminale ed esegui lo script di build:

```bash
./build.sh
```

Questo genererà un'applicazione macOS nativa chiamata `WAYD.app` direttamente nella cartella del progetto.

Per creare il file `.dmg` da distribuire (app universale Apple Silicon + Intel):

```bash
./make_dmg.sh
```

### 3. Avvio
Puoi avviare l'applicazione semplicemente facendo doppio clic su `WAYD.app` nel Finder, oppure da terminale eseguendo:

```bash
open WAYD.app
```
