# Seasons Anywhere! — v0.1 preview

Addon eksperimental për BeamNG.drive. Fokus: provo ngjyrat e vjeshtës në një hartë para se të shtohen efektet e tjera.

1. Vendose `Seasons-Anywhere-Preview.zip` (pa e çzipuar) në dosjen `mods` të user folder-it të BeamNG.drive.
2. Hape një hartë → **UI Apps → Add App → Seasons Anywhere!** → kliko **Autumn**. Provo ndryshimin e intensitetit, pastaj **Off** për të kthyer pamjen.
3. Te **Options → Controls**, kërko `Seasons Anywhere` për të caktuar tastet. Auto-Cycle i ndërron stinët çdo 12 sekonda simulimi dhe e kapërcen Winter kur mungon Snow Anywhere.
4. Për **Winter**, instalo veçmas Snow Anywhere origjinal. Ky addon aktivizon modin origjinal dhe lë cilësimet e tij të dimrit të paprekura; për t'i ndryshuar, përdor aplikacionin **Snow Weather**. Jashtë dimrit, origjinali çaktivizohet për të shmangur konfliktet. **Off** rikthen gjendjen e mëparshme të çelësit kryesor të Snow Anywhere.

### Çfarë ka dhe çfarë mungon

- Autumn: disa paleta të kuqe, portokalli dhe ari, si shumëzues të teksturave të bimësisë; mjegull e lehtë kur API-ja e hartës e mbështet.
- Spring dhe Summer: parapamje të gjelbërimit të freskët ose barit më të artë.
- Përputhja varet nga emrat e materialeve/teksturave dhe ngjyra e tyre bazë. Nuk zëvendëson teksturat e terrenit dhe nuk garanton mbulim të gjithë hartës. Nuk është verifikuar në lojë.
- Ende pa gjethe që bien, shi, lule rozë, rrugë të lagura, ndryshim të grip-it ose ndriçim sipas stinës.

### Çfarë u gjet në arkivin burimor

`snowmod.rar` përmban Snow Anywhere nga duckstz. Bootstrap-i Lua ngarkon kontrollin e motit, bimësisë dhe gjurmëve. Origjinali ka module të veçanta për materialet/terrenin, reshjet dhe shader-at, akullin, motin, si dhe sjelljen e gomave në Lua të automjetit. Ka një UI app dhe një kartë të cilësimeve Vue. Kodi i origjinalit shënon licencën CC BY-NC-ND 4.0; ZIP-i i këtij addon-i nuk përmban kod, tekstura, shader-a apo UI nga ai arkiv. Integrimi opsional përdor vetëm funksionet e ekspozuara të modit ekzistues.

Për ta ripaketuar ZIP-in nga rrënja e repozitorit: `(cd mod && python -m zipfile -c ../Seasons-Anywhere-Preview.zip scripts lua ui)`.
