# Listen over elbiler

`docs/biler.txt` er den liste, appen søger i. Appen henter den selv, så nye biler ikke kræver en ny version. Én linje pr. batteri:

    mærke|model|udgave|årgange|brugbar kWh|andre navne

- Kun elbiler til personer, der sælges eller har været solgt i Danmark. Ikke plug-in-hybrider.
- kWh er den del, man kan bruge (netto). Kendes kun det samlede tal, bruges det.
- Udgaver med samme batteri står på én linje.
- Sæt `# version:` til dags dato som ÅÅÅÅMMDD, hver gang noget ændres.
- Skifter en bil batteri uden at skifte navn, får den gamle linje et slutår, og den nye får sin egen linje. Det sker tit (Tesla Model 3 i 2025, Skoda Elroq i 2026), så tjek også biler, der allerede står her.
- Slet ikke gamle biler. De kører stadig. Sæt et slutår, når en udgave er afløst.

Før en ændring: `git show HEAD:docs/biler.txt > /tmp/gammel.txt && python3 biler/tjek.py /tmp/gammel.txt && node biler/proev.js`

`soeg.js` er den samme søgning som i appen (ios/App/Bilsoeg.swift på grenen iphone). Den bruges kun til prøven.
