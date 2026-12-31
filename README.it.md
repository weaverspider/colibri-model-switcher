# Colibrì Modelli

[English](README.md) · **Italiano**

Cambia con un clic il modello usato da [Colibrì](https://github.com/JustVugg/colibri) su Windows.

![La finestra di Colibrì Modelli con l'elenco dei modelli installati](docs/screenshot-it.png)

Su Windows la pagina Models di Colibrì non riesce a riavviare il server con un altro modello: funziona solo su Linux.
L'alternativa è spegnere Colibrì e rifare la configurazione da riga di comando. Questo piccolo programma lo fa per te.

> Progetto non ufficiale, non affiliato agli autori di Colibrì. Colibrì non è incluso: va installato prima.

## Cosa fa

- Elenca i modelli già presenti sul disco, con la dimensione e la velocità che Colibrì stima per il tuo PC.
- Cambia modello con un clic: spegne quello attuale, configura il nuovo, aspetta che sia pronto e apre la chat.
- Rimette il modello precedente se quello nuovo non parte.
- Accende e spegne Colibrì, e ne apre la chat.
- Regola i parametri: temperatura, lunghezza delle risposte, blocco dei loop, memoria della chat e contesto.
- Esporta i parametri in un file e li importa, per conservarne più versioni o portarli su un altro PC.
- Ha le istruzioni al suo interno: pulsante **Istruzioni** o tasto F1.
- Ti avvisa prima di interrompere una risposta in corso.
- È in italiano e in inglese. Segue la lingua di Windows, e un pulsante permette di cambiarla.

<p>
  <img src="docs/parameters-it.png" width="43%" alt="La finestra Parametri, con i valori per un modello piccolo">
  <img src="docs/instructions-it.png" width="54%" alt="Le istruzioni dentro il programma">
</p>

Non scarica modelli. I download incompleti compaiono nell'elenco ma non si possono scegliere, così uno scaricamento enorme non parte mai per sbaglio.

## Requisiti

- Windows 10 o 11 a 64 bit
- Colibrì, già configurato almeno una volta con `START-HERE.bat` (provato con le versioni 2.4.0 e 2.5.0)
- Python 3.10 o più recente, che serve anche a Colibrì

## Installazione

1. Scarica lo zip dall'[ultima versione](https://github.com/weaverspider/colibri-model-switcher/releases/latest) ed estrailo.
2. Avvia `ColibriModelli.exe`. Non c'è nulla da installare.

Il programma trova Colibrì dalla sua configurazione salvata, oppure in una cartella `colibri-v…` lì accanto. Se non lo trova, chiede la cartella.

Il programma non è firmato, quindi la prima volta Windows può mostrare un avviso di SmartScreen. Puoi anche compilarlo da te, come spiegato più sotto.

## Da sapere

- **Le velocità** sono stime fatte da Colibrì. Compaiono dopo il primo cambio, perché con un modello acceso risultano molto più basse del vero.
- **Chiudere il programma** non spegne Colibrì. Per quello c'è il pulsante **Spegni**.
- **Le impostazioni** sono in `%LOCALAPPDATA%\ColibriModelli`.
- **I parametri**, tranne il contesto, richiedono una piccola aggiunta al server di Colibrì. La installa il pulsante **Installa modulo**, nella finestra Parametri: aggiunge `loop_guard.py`, modifica `openai_server.py` e conserva l'originale come `openai_server.py.originale`. Provato con Colibrì 2.4.0 e 2.5.0; se il server è diverso da quello previsto non cambia nulla. Per tornare indietro rimetti l'originale al suo posto. Va rifatto quando installi una nuova versione di Colibrì.
- **Rete:** il programma comunica solo con il server Colibrì sul tuo PC.
- Per forzare la lingua di un singolo avvio usa `ColibriModelli.exe --lang=en` oppure `--lang=it`.

## Compilazione

Serve [Lazarus](https://www.lazarus-ide.org/) (provato con 4.8 e FPC 3.2.2). Non occorrono pacchetti aggiuntivi.

Apri `ColibriModelli.lpi` e scegli *Esegui > Compila*, oppure da terminale:

```
C:\lazarus\lazbuild.exe ColibriModelli.lpi
```

| File | Contenuto |
|---|---|
| `umain.pas` | La finestra |
| `ucontrols.pas` | Controlli disegnati a mano e colori |
| `ugdi.pas` | Disegno con bordi morbidi tramite GDI+ |
| `ucolibri.pas` | Ricerca di Colibrì, lettura dello stato, cambio di modello |
| `ulang.pas` | Le due lingue |
| `uabout.pas` | La finestra Informazioni |
| `uparams.pas` | La finestra Parametri |
| `uhelp.pas` | La finestra Istruzioni |
| `uinstall.pas` | Aggiunge il modulo dei parametri al server di Colibrì |
| `loop_guard.py` | Il modulo, incluso nel programma |

Gran parte della finestra è disegnata dal codice, quindi nell'editor visuale appare quasi vuota.

### Come avviene il cambio

Usa i comandi di Colibrì: `coli stop`, `coli setup --model … --no-start` e poi `coli start --background`.
Prima conserva una copia del file `setup.json` di Colibrì, che riscrive se un passaggio non riesce.

## Autore

Giuseppe Buttafuoco · [www.weaverspider.com](https://www.weaverspider.com)

## Licenza

[Apache License 2.0](LICENSE). Copyright 2026 Giuseppe Buttafuoco.
