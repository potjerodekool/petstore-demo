# Native analyse van de petstore-demo (stap 8)

Bijgewerkt op 2026-11-02. Dit is een analyse zonder toezegging. Er is **niets native gebouwd of geprobeerd**.
Elk punt is gemarkeerd: **[gemeten]** (nu nagekeken), **[uit notities]** (uit de projectnotities over de
native-backend, niet opnieuw gecontroleerd) of **[inschatting]**.

## 1. Waar we staan

- De JVM-variant werkt: 14 endpoints, 9 MockMvc-tests groen, alles gecompileerd door Nabu (`--backend=ASM`).
- De classpath van de app: **109 jars, ongeveer 34.000 klassen** [gemeten]. Het Spring-, Tomcat-, Hibernate-,
  Jackson-, H2- en Swagger-deel is dus verreweg het grootste deel; de eigen code is 32 Nabu-modules.
- Ter vergelijking: de picocli-cli-demo is de grootste native-LLVM-build tot nu toe: exe van 15 MB, 47 s
  buildtijd [uit notities].

## 2. Twee routes

### Route A: GraalVM `native-image` op de door Nabu gecompileerde klassen
- GraalVM CE 25.4.4.1.1 wordt gebruikt (`GRAALVM_HOME`) en MSVC wordt gevonden [uit notities].
- De cli-demo heeft al een `graal`-profiel dat dezelfde uitvoer geeft als het `llvm`- en `jvm`-profiel
  [uit notities]. Dat bewijst dat Nabu-bytecode door `native-image` kan.
- Spring Boot 4 heeft zelf ondersteuning voor native image via **Spring AOT**: `process-aot` genereert Java-bronnen
  en reflectie-/proxy-hints, `native-image` bouwt daarna met `-H:...` uit `META-INF/native-image`.
- **Obstakel 1 [inschatting]:** AOT genereert `.java`-bronnen (bean-definities, `*__BeanDefinitions`). Die moeten
  gecompileerd worden. Dat kan met `--compile-language-support` (Nabu compileert `.java`), maar dat is voor
  gegenereerde Spring-code nog niet geprobeerd en kan nieuwe compilerfouten opleveren (generics, indy, enkele
  honderden klassen).
- **Obstakel 2 [inschatting]:** AOT inspecteert de bean-klassen via reflectie, inclusief annotaties en
  generieke handtekeningen. Alle fixes uit `GAPS.md` (A1-A7) zijn precies dit soort fouten geweest; er zullen er
  meer zijn (o.a. `EnclosingMethod`, open punt B2, en array-waarden, B5).
- **Obstakel 3 [inschatting]:** Hibernate gebruikt ByteBuddy en bytecode-enhancement. Onder GraalVM werkt dat
  alleen met build-time enhancement; de Spring/Hibernate-AOT-ondersteuning doet dat, maar alleen als de
  entity-klassen netjes `@Entity`-annotaties en velden hebben zoals javac ze maakt.
- **Kosten [inschatting]:** een uur of enkele dagen voor een eerste proef; het onzekere deel zijn
  de compilerfouten die dit boven water haalt.

### Route B: de eigen LLVM-backend (`native-backend`)
- De backend compileert bereikbare JDK- en jar-bytecode mee en leest reflectie-roots uit
  `META-INF/native-image/**` [uit notities]. Er zijn eigen implementaties voor threads (pthreads onder een GIL),
  continuations, uitzonderingen en methode-reflectie.
- Wat voor Spring Boot nodig is en volgens de notities **niet of niet aantoonbaar** bestaat:
  - **`defineClass` / eigen classloaders:** `jcl_lite.c` is VM-gebonden en bevat geen runtime-klassegeneratie
    [gemeten: geen `defineClass` in `runtime/*.c`]. CGLIB en ByteBuddy (Spring configuratieklassen, Hibernate-proxies)
    kunnen dus alleen via AOT/build-time.
  - **`java.lang.reflect.Proxy`:** `ProxySupport` in `jcl_lite.c` bedient `Method`-objecten, geen dynamische
    interface-proxies [gemeten: de regels gaan over methode-reflectie]. Spring Data-repositories, `@Transactional` en
    JPA's `EntityManager` zijn proxies.
  - **Annotatie-introspectie met generieke typen:** Spring leest `ParameterizedType` / `ResolvableType` uit
    handtekeningen. Of de reflectiemetadata dat levert, is niet onderzocht.
  - **Class-path scanning, `ServiceLoader`, resources (`getResourceAsStream`):** Tomcat, Hibernate en Jackson laden via
    `META-INF/services`. Er is wel *iets* voor resources en `ServiceLoader` in de backend (3 respectievelijk 1 bestand),
    de omvang is niet onderzocht.
  - **Schaal:** 34.000 klassen is een orde groter dan de picocli-demo; buildtijd en .ll-grootte (94 MB voor een
    kleine test, 15 MB exe voor picocli) zouden fors groeien [inschatting].
  - **Windows-specifiek:** `libwinpthread-1.dll` is nodig en een AV-quarantaine op `e2e*.exe` is bekend [uit notities].
- **Kosten [inschatting]:** maanden, geen dagen. Elk van de bovenstaande punten is een eigen onderdeel van een JVM.

## 3. Aanbeveling

1. **Niet beginnen met Route B voor deze demo.** Het is een project op zich en de demo is geen goede eerste
   testcase; een kleinere toepassing zonder Spring (bijv. een HTTP-server met `com.sun.net.httpserver`, of Javalin)
   test de backend veel gerichter.
2. **Route A is de realistische native-demo**, en bovendien een goede stresstest voor de frontend. Als je die wilt,
   dan in deze volgorde (elke stap is afzonderlijk te stoppen):
   1. `spring-boot:process-aot` op de gecompileerde klassen draaien en kijken of het zonder fouten genereert.
      Dit toetst of de annotaties en generieke typen die Nabu schrijft kloppen.
   2. De gegenereerde `.java` laten compileren met `--compile-language-support`.
   3. `native-image` proberen, eerst alleen met de eigen klassen en Spring Boot starter-web zonder JPA, daarna JPA.
   4. Het cli-demo-patroon kopiëren: een `graal`-profiel in de `pom.xml` en een `verify.ps1`-variant die de
      endpoints in `PetstoreApiTest` tegen de native exe draait.
3. Leg de uitkomst van stap 1 vast voordat je verder gaat: dat is het goedkoopste meetpunt voor "hoe goed is
   de Nabu-uitvoer voor Spring".

## 4. Wat ik niet weet

- Of Spring AOT op Nabu-klassen zonder meer werkt. Dit is de grootste onbekende en de eerste proef.
- Of H2 en Hibernate als native image in dezelfde configuratie draaien als met javac-klassen.
- Hoeveel van de LLVM-backend (Route B) Spring Boot al raakt. Dat vraagt een proef met de kleinste Spring-app
  (alleen `spring-boot-starter-web`) en de optie `-Dnabu.reachability.why=...` om te zien wat er binnenkomt.

---

## 5. Resultaat van de eerste proef (route A), 2026-11-02

Uitgevoerd met GraalVM CE 25.4.4.1.1 op de door Nabu gecompileerde klassen. Scripts: `native.ps1` (bouwt en test),
`agent.ps1` (verzamelt reflectie-metadata met de tracing agent), profiel `-Paot` in de `pom.xml`.

| Stap | Uitkomst |
|------|----------|
| `spring-boot:process-aot` op de Nabu-klassen | **Slaagt** zonder fouten. Spring leest entities, repositories (afgeleide queries worden correct JPQL), controllers en DTO's goed uit. 114 bronnen, 724 reflectie-hints, 5 repository-JSON's. |
| De 114 gegenereerde `.java`-bronnen met Nabu compileren (`mvn -Paot compile`) | **Bijna.** Twee compilerbugs gevonden en gerepareerd (zie hieronder). Eén fout blijft: `OpenApiConfiguration$$SpringCGLIB$$0` wordt niet gevonden (klasse bestaat alleen als bytecode, door Spring gegenereerd, met `$$` in de naam). Er is ook een vreemd gedrag: met de CGLIB-klassen in `target/classes` ging `javax.sql.DataSource` ineens niet meer op te lossen; niet uitgezocht. |
| `native-image` op `target/classes` + `target/spring-aot/main/classes` + 79 runtime-jars | **Slaagt**: exe van 81-115 MB, 2-2,5 minuten, piek 4,7 GiB RSS. |
| Start van de exe | Spring Boot start, Tomcat start (na metadata van de agent), Hibernate **faalt** in `entityManagerFactory`. |

### Waar het strandt
`net.bytebuddy.utility.Invoker$Dispatcher`: Hibernate's `BytecodeProviderImpl` (ByteBuddy) wil bij het opstarten
een klasse definiëren. Dat kan in een native image niet. `-Dhibernate.bytecode.provider=none` (bouwtijd en
runtime) veranderde dat niet; de provider wordt blijkbaar via `ServiceLoader` gekozen vóór die instelling telt.
De gebruikelijke route is Hibernate-bytecode-enhancement tijdens de build (Hibernate-Maven-plugin) plus de
bytecode-provider uitschakelen; dat is **niet geprobeerd**. Het is geen Nabu-probleem maar een
Hibernate/GraalVM-integratievraag.

### Wat dit zegt over Nabu
- De door Nabu geschreven bytecode wordt door Spring AOT en `native-image` zonder bezwaar verwerkt.
  Er is tot aan de Hibernate-start **geen enkele fout in de Nabu-uitvoer** gevonden (geen `VerifyError`,
  geen ontbrekende annotaties of generieke typen).
- De AOT-bronnen vroegen wel om twee compilerfixes (commit `8f0da24`):
  1. `protected` leden van een superklasse in een ander pakket waren niet aanroepbaar vanuit een subklasse
     (`super(...)` en een generieke `protected` methode). Binnen één module moest het pakket gelijk zijn.
  2. Een klassebestand met een methodedescriptor naar een ontbrekende klasse gaf een `NullPointerException`.
- Alles wat nog ontbrak (Tomcat, jboss-logging) was reflectie-metadata, geen compilerprobleem. De tracing
  agent levert dat (`src/main/resources/META-INF/native-image/agent`). Een kanttekening: de agent mist
  `ServiceLoader`-constructors; `.../manual` bevat daarom de providers van Hibernate/Jackson/Jakarta/H2.

### Valkuilen tijdens de proef
- Een oude instantie op poort 8080 beantwoordde de aanroepen. De eerste "succesvolle" run was dus ongeldig: dat was de
  JVM van de tracing agent die na `Stop-Process` bleef draaien (het commando bevatte `@target/agent-args.txt`, niet
  `petstore.Main`). Controleer met `netstat -ano | findstr :8080` vóór je een resultaat gelooft.
- `mvn dependency:build-classpath` negeert `-Dmdep.includeScope=runtime`; `-DincludeScope=runtime` werkt. Met
  testjars in de classpath start de exe niet (`ExcludeFilterApplicationContextInitializer`).
- Opdrachtregel te lang voor `native-image.cmd`: gebruik een `@argfile`.

### Vervolg (in volgorde van opbrengst)
1. Hibernate-enhancement tijdens de build + bytecode-provider uit; kijken of de exe daarna start. Dat is de
   enige bekende blokkade.
2. Alle 9 `PetstoreApiTest`-scenario's tegen de exe laten lopen (nu zijn er alleen `native.ps1`-aanroepen).
3. De CGLIB-klassenaam in Nabu oplossen (`Name$$Suffix$$0` in een bron) zodat `-Paot compile` geheel slaagt, en
   de `javax.sql`-vreemdigheid uitzoeken.

---

## 6. Tweede proef: de native exe draait (2026-11-02)

**Resultaat: de petstore draait als native image, gebouwd uit de door Nabu gecompileerde klassen.**
`smoke.ps1` start `target\native\petstore.exe`, controleert dat poort 8080 van dat proces is, en doet 26 controles
(seed-data, alle pet-, store- en user-endpoints, foutbodies, form-update, multipart-upload): **alle geslaagd**.

| | |
|--|--|
| Exe | 123 MB, bouwen 2 min 32 s, piek 6,4 GiB RSS |
| Opstarten | `Started Main in 0.204 seconds` (JVM: ongeveer 3 s) |
| Hibernate | H2 in het geheugen, ddl `create-drop`, afgeleide queries en seed-data werken |

### Wat de Hibernate-blokkade was
Hibernate 7.4 kiest zijn bytecodeprovider **alleen** via `ServiceLoader` (de property `hibernate.bytecode.provider` bestaat in
deze versie niet meer, dus `-D...=none` deed niets). Zonder service-registratie valt het terug op
`org.hibernate.bytecode.internal.none.BytecodeProviderImpl`. De ByteBuddy-registratie staat in `hibernate-core`
zelf. Oplossing in `native.ps1`: voor de native build een **kopie** van `hibernate-core` zonder
`META-INF/services/org.hibernate.bytecode.spi.BytecodeProvider`. De JVM-build blijft ongewijzigd.
Bytecode-enhancement tijdens de build was dus niet nodig: alle associaties zijn `EAGER` en de entities werken met
de reflectie-gebaseerde no-op provider.

### Wat er verder voor nodig was
- Reflectie-metadata van de tracing agent (`agent.ps1`, `META-INF/native-image/agent`) voor Tomcat en Spring.
- Handmatig gegenereerde hints (`META-INF/native-image/manual`): alle `*_$logger`/`*_$bundle`-klassen van
  jboss-logging (54 stuks, Hibernate) en de `ServiceLoader`-providers van Hibernate, Jackson, Jakarta en H2.
  Deze lijst was een keer zoekgeraakt toen ik hem verving door de agent-uitvoer; dat gaf
  `Invalid logger interface ... (implementation not found)`.
- Een runtime-classpath zonder testjars en een `@argfile` voor `native-image`.

### Open na deze proef
- De exe gebruikt `target/spring-aot/main/classes` (door javac gecompileerd), niet de door Nabu gecompileerde AOT-bronnen:
  één bron (`OpenApiConfiguration$$SpringCGLIB$$0`) is voor Nabu nog onoplosbaar (GAPS G10).
- De hints voor `manual` en `agent` zijn gegenereerd op deze classpath; bij een andere afhankelijkheid moet
  `agent.ps1` opnieuw draaien.
- Het patchen van `hibernate-core` is een omweg; Spring/Hibernate kennen hiervoor een officiële route
  (build-time enhancement), die we niet nodig hadden maar voor lazy loading wel zouden moeten onderzoeken.
- De MockMvc-tests draaien niet tegen de exe; `smoke.ps1` dekt dezelfde scenario's via HTTP.

---

## 7. Nabu en de door Spring AOT gegenereerde bronnen (2026-11-02, na sectie 6)

Doel: de 114 AOT-bronnen met Nabu compileren in plaats van javac.

| Stap | Uitkomst |
|------|----------|
| Symbolen oplossen | **Slaagt nu.** `OpenApiConfiguration$$SpringCGLIB$$0` wordt gevonden (commit `3c994a4`; GAPS G10). Daarvoor stonden de CGLIB-klassen alleen in `target/spring-aot/main/classes`; ze moeten in `target/classes` staan (zoals Spring's eigen build doet). |
| Bytecode genereren | **Faalt** op de eerstvolgende bug: een klasse met `__` in de naam gaf `Invalid owner ... Foo//BeanDefinitions` (gerepareerd, `3c994a4`, G10b). Daarna: `new JpaEvaluationContextExtension(args.get(0))` (constructor met `char`, generieke `get`) geeft "expected I, but found R" (G13, **open**). |

De AOT-bronnen zijn dus een bruikbare, brede testset voor de Nabu-frontend en -backend: elke ronde levert een nieuwe,
echte compilerbug. Het is nog niet bekend hoeveel er nog volgen; de exe uit sectie 6 gebruikt de javac-versie.

## 8. Alle AOT-bronnen met Nabu gecompileerd; de exe daaruit start nog niet (2026-11-02)

- `mvn -Paot -DskipTests compile` (na `process-aot` en het kopiëren van de `*SpringCGLIB*`-klassen naar `target/classes`):
  **BUILD SUCCESS**, dus Nabu compileert alle 114 door Spring AOT gegenereerde bronnen (commits `3c994a4`, `5fac683`).
- `native.ps1` bouwt daarmee wel een exe, maar die start niet: de Nabu-versie van
  `AutoConfigurationPackages__BeanDefinitions$BasePackages` heeft een `VerifyError` (op de JVM met
  `-Dspring.aot.enabled=true` goed te zien). Oorzaak: G14, een varargs-aanroep met één array-class-literal
  (`forConstructor(String[].class)`) wordt niet in een `Class[]` verpakt.
- De werkende exe uit sectie 6 gebruikt de javac-versie van de AOT-klassen (zet `target/classes` dan zonder de
  Nabu-versie van de AOT-bronnen: draai `process-aot` en `native.ps1` zonder `-Paot compile`).
- Sinds de `-Paot`-compile staan de Nabu-AOT-klassen in `target/classes`; verwijder ze (`mvn clean`, opnieuw
  `compile`, `process-aot`) om weer de werkende exe te bouwen.

## 9. Resultaat: de exe uit alleen Nabu-gecompileerde klassen werkt (2026-11-02)

Na de reparaties G10-G20 (zie `GAPS.md` sectie H):
- `mvn -Paot compile` compileert alle 114 AOT-bronnen met Nabu.
- De app start op de JVM met `-Dspring.aot.enabled=true` (`Started Main in 3,8 s`) en `smoke.ps1 -Url` slaagt volledig.
- `native.ps1` bouwt daaruit een exe (123 MB) die start in 0,19 s; `smoke.ps1` slaagt volledig (26 controles).
  Dit is dus de hele keten: eigen code, entities, controllers én de door Spring gegenereerde bean-definities zijn door
  Nabu gecompileerd; alleen de afhankelijkheden zijn bytecode van derden.

Volgorde (plain Maven, niet mvnd, voor een verse JVM): `mvn clean compile spring-boot:process-aot`, de `*SpringCGLIB*`-klassen uit
`target/spring-aot/main/classes` naar `target/classes` kopiëren, `dependency:build-classpath -DincludeScope=runtime
-Dmdep.outputFile=target/cp-runtime.txt`, `mvn -Paot compile`, `native.ps1`, `smoke.ps1`.

## 10. Eén commando en een schone herbouw (2026-11-03)

Alle stappen uit sectie 9 zitten nu in `native-build.ps1`:

```
.\native-build.ps1             # clean, process-aot, CGLIB-klassen kopiëren, cp-runtime, -Paot compile, native.ps1
.\native-build.ps1 -SkipAot    # alleen opnieuw native-image (target\ blijft staan)
.\smoke.ps1                    # start target\native\petstore.exe en draait 33 controles
.\smoke.ps1 -Url http://localhost:8080   # tegen een al draaiende instantie
```

Schone herbouw geverifieerd op 2026-11-03: `native-build.ps1` eindigt met exit 0, `petstore.exe` is 135 MB en
start in 0,235 s, `smoke.ps1` meldt 33 x OK en 0 x FOUT.

Aandachtspunten:
- Poort 8080 moet vrij zijn. `native-build.ps1` en `smoke.ps1` controleren alleen op luisterende sockets
  (`-State Listen`); eerder telde `native-build.ps1` ook TIME_WAIT-verbindingen (PID 0) mee en weigerde dan te starten.
  Een oude `petstore.exe` stop je met `Stop-Process -Name petstore`.
- `smoke.ps1` zonder `-Url` start de exe en laat die draaien (het script stopt hem niet). Stuur de uitvoer naar een
  bestand (`> log 2>&1`) in plaats van een pipe, anders blijft de aanroeper hangen op het kindproces dat de pipe open houdt.
- De body van `v3/api-docs.yaml` (content-type `application/vnd.oai.openapi`) komt in PowerShell als `byte[]` binnen;
  `smoke.ps1` zet die om naar tekst voordat het `-like` toepast.

## 11. Native met nabu-native-image (LLVM-backend van Nabu, zonder GraalVM) (2026-11-04)

Script: `nabu-native.ps1` (zelfde classpath en hints als `native.ps1`, met de gepatchte hibernate-core). Het roept
`java` rechtstreeks aan, omdat de `.cmd`-launcher de classpath afkapt op 8191 tekens. Opties:
`-JvmArgs '-Xmx9g','-Dnabu.llvm.partitions=8','-Dnabu.llvm.codegenThreads=1','-Dnabu.inlineInfo=false'`, `-Exclude`
(standaard alle Hibernate-dialecten behalve H2), `-KeepWork`; extra argumenten voor `nabu-native-image` zoals `-O0` horen in
`$cmdArgs`.

**Stand: er is nog géén exe.** De hele keten tot en met codegen van 7 van de 8 partities werkt; de laatste partitie en het
linken zijn nog niet gelukt omdat de machine (32 GB, ~24 GB vrij) vol raakte. Gemeten (36.109 modules, 28.845 klassen,
203.534 methoden in de closure):

| Fase | Tijd | Geheugen (java-proces) |
|------|------|------------------------|
| closure + lowering | 30 s | tot ~9 GB |
| emitAll (IR -> LLVM-IR) | 120 s | ~17 GB |
| .ll schrijven (2,8 GB) + validate | 43 s | ~17 GB |
| split in 8 partities (parse + strip) | 27 s + ~100 s per partitie | piek ~20 GB per partitie |
| codegen -O0 per partitie | ~57 s | |

Wat het geheugen bepaalt: de volledige LLVM-module van 200.000 functies (+ de Java-heap van 9 GB), en bij het splitsen leest
elke partitie de hele bitcode in. Met 4 partities tegelijk (of met `default<O2>`) komt het op 23 GB; één partitie tegelijk
(`codegenThreads=1`) blijft op ~20 GB, net te veel voor een marge van 3 GB op deze machine.

Compilerfouten die dit opleverde en zijn opgelost (nabu commits `5d2421c`..`b7ccb5e`): dode `athrow` in CGLIB-haken, een
itable-slotmap per klasse (OOM), `findLayoutForVtableSlot` en `collectInterfacesWithImplementers` kwadratisch (emit duurde
>20 min, nu 2 min), statische velden van een ontbrekende superklasse (`log4j-core` ontbreekt), blokken zonder terminator,
float-negatie in double, `Unreachable` als terminator. Nieuw: `nabu-native-image --exclude <prefix>`,
`-Dnabu.reachability.stats=<diepte>`, `-Dnabu.reachability.why=<tekst|@prefix>`, `-Dnabu.llvm.codegenThreads`.

Open:
- Geheugen van de partitiefase (idee: elke partitie zijn eigen bitcode-bestand schrijven in plaats van de hele module
  N keer te parsen; of de Java-IR vrijgeven vóór de codegen).
- De backend meldt 16.784 aangeroepen JDK-functies in 4.512 klassen zonder implementatie (native/niet gevonden); die
  stoppen het programma als ze draaien (`petstore.unresolved.txt`). Of de app start is dus onbekend.
- `-Dnabu.inlineInfo=false` is nodig voor het geheugen (anders een DWARF-subprogram voor alle 200.000 functies); JDK- en
  bibliotheekframes ontbreken daardoor in stacktraces.
- De closure is groot omdat Spring Data (12,6k methoden), Jackson 2 én 3, Hibernate (~35k) en de JDK-XML-stack (7,7k)
  bereikbaar zijn; `--exclude` van de ongebruikte dialecten bespaarde maar ~2,5%.

Meten: `measure-native.ps1` bouwt met `--timings` (tijd en piekgeheugen per stap, ook in `petstore.timings.json`) en meet
daarna met `load.py` de requests per seconde van drie endpoints (Python 3 en poort 8080 vrij).
