# Gatenlijst: wat de petstore-demo liet zien

Bijgewerkt op 2026-11-02. Status: **gerepareerd** (commit in `C:\projects\nabu`), **open** (bekend, niet
gerepareerd) of **niet geverifieerd**.

## A. Nabu-compiler: gerepareerd tijdens de demo

| # | Symptoom | Oorzaak | Commit |
|---|----------|---------|--------|
| 1 | `ClassCastException` bij `implementation = int.class` in een annotatie | `TypeEnter` behandelde een class-literal van een primitief of array als variabele; `BytecodeHelper.createDescriptor(TypeMirror)` gaf overal `Object` | 9a3a569 |
| 2 | Spring: `innerAccessFlags is null` | De ASM-backend schreef geen `InnerClasses`-attribuut voor geneste klassen | 42ce1ab |
| 3 | `LazyInitializationException`: `@ManyToOne(fetch = EAGER)` kreeg geen fetch-type | `ResolverPhase` overschreef de annotaties van `TypeEnter`, waarbij enum-, geneste- en constante-waarden wegvielen | 8133ee0 |
| 4 | `"\n"` in Nabu-broncode bleef backslash + `n` | De Nabu-frontend verwerkte escapes in string- en char-literals niet | ec679d5 |
| 5 | `NoSuchMethodError` bij `builder.contentType(...)` (MockMvc) | Typevariabele van de klasse in een methodesignatuur kreeg bovengrens `Object`, dus een `Object`-retourtype in de aanroepdescriptor | 320f0f9 |
| 7 | `@X(Foo.class)` crashte met `ClassCastException`; `@X("v")` verdween stil | De Nabu-frontend maakte van `@X(v)` geen `value = v` (de Java-frontend wel) | zie `git log` (Nabu frontend: @X(v)) |
| 6 | `name = NAME` in een annotatie verdween stil | `TypeEnter.toAnnotationValue` kende geen kale identifier | zie `git log` (Annotations: bare constants) |

## B. Nabu-compiler: open

1. ~~Kale constante als annotatiewaarde~~: gerepareerd (A6). Alleen constanten van de huidige of een omsluitende klasse; een statisch geïmporteerde constante (`import static`) is niet getest.
2. **`EnclosingMethod`-attribuut ontbreekt** voor anonieme en lokale klassen. *Niet geverifieerd*; Spring en
   reflectie (`getEnclosingMethod`) kunnen er last van hebben.
3. **Typevariabelen van omsluitende klassen** worden bij het inlezen van een methodesignatuur nog niet
   meegenomen voor geneste (niet-statische) klassen. De fix voor #5 seedt alleen de typevariabelen van de eigen
   klasse. *Niet geverifieerd.*
4. **Stille fouten**: gaten 3 en 6 uit A gaven geen compilerfout of waarschuwing maar een runtimefout ver weg
   van de oorzaak. Een waarschuwing bij een weggegooide annotatiewaarde zou veel tijd schelen.
5. **Array-waarden in Nabu**: `final var names = annotation.value(); names[0]` gaf een `ClassCastException`
   (CArrayType → DeclaredType) en `x.value()[0].getSimpleName()` gaf `Unexpected selector type: CArrayAccessExpressionTree`.
   Gevonden bij het schrijven van een test. **Gerepareerd** in nabu `5319fe6`: (a) `combineExpressions` kende geen
   array-access als selector (`x.f()[0].g()`); (b) het type van een `var`-variabele is een `VariableType`-wrapper, die
   `ResolverPhase.visitArrayAccess` en `CompleteMethodResolver.getTypeOf` niet uitpakten, waardoor de aanroep op het
   element stil wegviel. Tests: `NabuSingleElementAnnotationRunTest` (`annotationArrayValueIndexed*`). Daarnaast
   `7411343`: lambda in een statische/default interfacemethode kreeg een `Methodref` in plaats van `InterfaceMethodref`.
6. **Native-backend niet gedraaid** met de wijzigingen (`IRModule.innerClasses` is additief). Zie stap 8.

## C. Generator (`open-api-maven-plugin` 1.1-SNAPSHOT)

1. Werkt alleen onder **JDK 21** (`NPE` op `java.lang.String` onder JDK 25). `generate.ps1` zet dat goed.
2. Verwacht **OpenAPI 3**; swagger 2 moet eerst worden geconverteerd (hier met swagger-parser).
3. Valt om over `content: {}`, inline schema's in `application/x-www-form-urlencoded` en over
   enum-itemtypes in queryparameters. Workarounds staan in `src/main/openapi/openapi.json`: schema's een naam
   geven, `content` verwijderen en `findByStatus` als `List<String>` declareren.
4. Voor een formulier (`application/x-www-form-urlencoded`) komt `@RequestBody` op de parameter, wat een 415
   geeft. De controller zet zelf `@ModelAttribute`. Beter: `@ModelAttribute` of `@RequestParam` genereren.
5. Padparameters krijgen `@PathVariable(required = false)`.
6. Multipart-velden (`file`, `additionalMetadata`) zijn `@RequestPart`; een `@RequestParam` werkt dus niet,
   ook niet in tests.
7. Het gegenereerde model heeft een all-args constructor. Jackson 3 geeft dan `null` voor een ontbrekende
   primitieve. Workaround: `spring.jackson.deserialization.fail-on-null-for-primitives=false`.

## D. Demo: bewuste vereenvoudigingen

1. Ids worden bij `id == 0` bepaald met `max(findAll()) + 1`: niet veilig bij gelijktijdige aanroepen.
   Alternatief: `@GeneratedValue` of een sequence.
2. Status staat als `String` in de entity; de enum zit alleen in het DTO.
3. Mapping entity ↔ DTO is met de hand geschreven (geen MapStruct; annotatieprocessors in Nabu zijn niet
   geprobeerd).
4. Login-token is `"logged in user session:" + millis`; geen echte sessie of beveiliging.
5. Foutbodies (`ApiResponse` met code/type/message) en seed-data (`DataSeeder`) zijn gedaan in stap 5. Er is geen generieke `Exception`-handler: onverwachte fouten blijven een standaard Spring-500.
6. Geen validatie: `spring-boot-starter-validation` zit in de pom, maar de gegenereerde modellen worden niet
   met `@Valid` gebruikt.
7. De tests gebruiken de H2-database in het geheugen en delen de context; testdata gebruikt vaste ids
   (1001, 1002, 2001, 3001).

## E. Taalgebruik in Nabu dat opviel

- Veld: `private x : T;`, functie: `public fun f(p: T): R`, annotaties op parameters: `@ModelAttribute body: T`.
- Er is geen kortere vorm voor statische imports gebruikt; in de tests staan volledige `MockMvcRequestBuilders.`-
  aanroepen. *Niet onderzocht of `import static` werkt.*
- Lambdas komen in de demo niet voor; of ze met Spring-callbacks werken is niet getest.

## F. Werkwijze-valkuilen

- Een oude instantie op poort 8080 laat een nieuwe start stil mislukken terwijl `curl` het oude gedrag blijft
  tonen.
- `mvn clean` is nodig na compilerwijzigingen: de Nabu-plugin compileert incrementeel en laat verouderde
  klassen staan (`verify.ps1` doet dit al).
- Na een wijziging in de compiler moeten `compiler-api`, `nabu-lang` en `compiler` opnieuw worden
  geïnstalleerd (`verify.ps1 -Rebuild`).

## G. Gevonden bij de native-proef (stap 8, zie NATIVE.md)

| # | Symptoom | Status |
|---|----------|--------|
| 8 | Subklasse in ander pakket kan `protected` constructor (`super(...)`) of generieke `protected` methode van de superklasse niet aanroepen | gerepareerd, `8f0da24` |
| 9 | `NullPointerException` bij het inlezen van een klassebestand waarvan een methodedescriptor een ontbrekende klasse noemt | gerepareerd, `8f0da24` |
| 10 | Bron verwijst naar `Name$$SpringCGLIB$$0` (alleen als bytecode aanwezig, met `$$`): "Failed to resolve symbol" | **gerepareerd**, `3c994a4`: een `$` naast een andere `$` (of aan begin/eind) is geen scheiding tussen buitenste en geneste klasse |
| 10b | Klasse met een dubbele underscore (`Foo__BeanDefinitions`) gaf `Invalid owner ... Foo//BeanDefinitions`: de backend zette elke `_` in de IR-naam terug naar een punt | **gerepareerd**, `3c994a4`: eigenaar wordt opgezocht in de klassen van de compilatie; ook de definitienaam van methoden in lid-klassen met `_` |
| 11 | `import javax.sql.DataSource` (java.sql-module) faalt vanaf de tweede compilatie in dezelfde JVM; los draait het. Hangt dus niet van een classpath of van de CGLIB-klassen af, zoals eerst gedacht. Reproduceert zonder de `$`-fix, met elke eerdere `*RunTest` | **open**, de twee tests `javaSqlTypesAreVisible*` in `ProtectedInheritedMembersRunTest` zijn `@Disabled`. Raakt waarschijnlijk de nabu-daemon. |
| 13 | `new JpaEvaluationContextExtension(args.get(0))` (constructor met `char`, `<T> T get(int)`) geeft "Argument 1: expected I, but found R": de generieke retourwaarde wordt niet naar `Character` gecast en uitgepakt | **gerepareerd**, `5fac683`: methode-resolutie laat een niet-geïnfereerde `T` toe voor een primitieve parameter; IR cast het erased resultaat naar de wrapper vóór het uitpakken (methode- én constructorargumenten); `Character.charValue()` kreeg ten onrechte `int` als retourtype (`NoSuchMethodError`). Alle 114 AOT-bronnen compileren hiermee met Nabu (`mvn -Paot compile`: BUILD SUCCESS). |
| 14 | `BeanInstanceSupplier.<T>forConstructor(String[].class)`: een varargs-aanroep (`Class<?>...`) met één array-class-literal wordt niet in een `Class[]` verpakt. Gegenereerde bytecode: `VerifyError: Bad type on operand stack, Class is not assignable to Class[]`. Alleen zichtbaar bij het draaien: de exe uit de Nabu-AOT-klassen start daardoor niet (`NoSuchMethodError`-melding in de native image). | **open**; gereproduceerd in `ProtectedInheritedMembersRunTest.varargsCallWithOneArrayClassLiteral` (`@Disabled`) |
| 15 | `native-backend`: `BoehmBackendTest.gcInitAndReflectionShareOneCtorArray` en `ClassLiteralObjectTest.objectVtableIsRegisteredBeforeOrdinaryConstructors` falen (global-ctors in de LLVM-IR). Falen ook met de G13-wijzigingen teruggedraaid (op `3c994a4`); niet vergeleken met oudere commits. | **open**, niet onderzocht |
| 12 | Hibernate in een native image: ByteBuddy-bytecodeprovider wil klassen definiëren | **opgelost** met een gepatchte `hibernate-core` (zonder ServiceLoader-registratie) in `native.ps1`; geen Nabu-probleem, zie NATIVE.md sectie 6 |

## H. Gerepareerd bij het compileren van de Spring-AOT-bronnen met Nabu (2026-11-02)

De AOT-bronnen bleken een brede testset: elke ronde gaf een nieuwe echte compilerbug. Alle commits staan in `C:\projects\nabu`.

| # | Symptoom | Oorzaak / oplossing | Commit |
|---|----------|---------------------|--------|
| 11 | `import javax.sql.DataSource` faalde afhankelijk van de volgorde (leek "vanaf de tweede compilatie in een JVM") | `SymbolTable.getPackage` valt terug op het enige pakket met die naam in welke module dan ook; was `java.sql.rowset` eerder voltooid dan `java.sql`, dan werd het exportpakket `javax.sql` van java.sql het lege ouderpakket van `javax.sql.rowset`. De volgorde volgt hash-volgorde. `AsmModuleBuilder` voert nu pakketten van exports/opens in de eigen module in (`enterOwnPackage`). De twee `javaSqlTypesAreVisible*`-tests staan weer aan. | `e70ff2e` |
| 14 | `forConstructor(String[].class)` (varargs met één array-class-literal) werd niet in een `Class[]` verpakt (`VerifyError`) | De IR-type van een class-literal draagt de descriptor van de genoemde klasse (`[Ljava/lang/String;`); een class-literal is nooit de varargs-array. `TypeEnter` typeert `X.class` nu ook als `Class<X>`. | `8b8e509` |
| 16 | `dispatcherServlet(args.get(0))`: `Object` waar `WebMvcProperties` verwacht werd | Het erased resultaat van een generieke aanroep wordt naar het parametertype gecast (methode- en constructorargumenten). | `97af62d` |
| 17 | `InstanceSupplier.using(...)`: `IncompatibleClassChangeError ... must be InterfaceMethodref` | Alleen JDK-interfaces en die van dezelfde compilatie waren bekend; `ClassPathInterfaces` leest de toegangsvlaggen van interfaces op het classpath. | `309951c` |
| 18 | `Outer.Nested::new` voor een statische geneste klasse uit een jar: `NoSuchMethodError ...<init>(Outer)` | `static` staat alleen in het `InnerClasses`-attribuut. `AsmClassBuilder` past die vlaggen (static, private, protected) toe. | `6bbc1d7` |
| 19 | `new BasePackages(args.get(0))` (varargs, resultaat is zelf de array): `ArrayStoreException` | Een niet-geïnfereerd generiek aanroepresultaat is de array zelf (javac fase 1). | `35562af` |
| 20 | `instance.settings = resolver.resolve(bean)`: `VerifyError` bij `putfield` | Cast naar het type van de linkerkant bij toewijzing. | `5f27117` |

Open: G15 (twee `native-backend`-tests), en de lambda in een statische interfacemethode (`static Maker of() { return () -> name; }`) geeft
`IncompatibleClassChangeError: ... CONSTANT_MethodRef and should be CONSTANT_InterfaceMethodRef` (gezien tijdens een test, niet opgelost).
