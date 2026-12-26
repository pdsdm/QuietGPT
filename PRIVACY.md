# QuietGPT Privacy Policy

Effective date: 26 December 2026

[Español](#política-de-privacidad-de-quietgpt)

QuietGPT is an iPhone app with a keyboard and a chat. It is published by the developer `pdsdm`.

## Summary

The developer of QuietGPT does not collect your data. QuietGPT has no account, no server, no analytics and no ads. Your chat history and settings stay on your iPhone. Web search sends key words to Wikipedia, or your question to a search service: Parallel, Exa, You.com or Firecrawl. It needs no account and no key. It can start automatically for questions about facts, for news and for questions that ask for an explanation, and you can turn that off. The LFM3 language files by Liquid AI, the Granite search files by IBM and the llama.cpp tokenizer code run on your iPhone.

## Data that stays on your iPhone

| Data | Where it stays | How to remove it |
|---|---|---|
| Chats | A private app folder, with iOS file protection. iCloud Backup and computer backups do not include it | **Delete all data** in Settings, or delete the chat |
| Files that you add, and the index that finds text in them by meaning. The index has passages of the files and numbers that the app calculates from them | A private app folder, with iOS file protection. Backups do not include it | Delete the file in the Files tab, or **Delete all data** |
| Workflows and their saved news results | A private app folder that the app can read after the first unlock of the iPhone. Backups do not include it | Delete the workflow, or **Delete all data** |
| Rules, styles, people and keyboard settings | A folder that the app and the keyboard share. Backups do not include its settings file | **Delete all data** in Settings |
| Recent emojis and the keyboard language | The keyboard's own storage | Delete the app |
| Network counts: bytes sent and connections opened by QuietGPT | The folder that the app and the keyboard share. These are numbers only | Delete the app |
| Optional MCP connector address and access token | Keychain on this iPhone | Remove the connector in the chat or choose **Delete all data** |
| Optional keys and sign-ins of installed apps | Keychain on this iPhone. Each one is sent only to its own server | Remove the app or choose **Delete all data** |
| Prepared chat engine files. iOS makes them from the files in the app the first time the chat starts. They contain none of your text | A private app folder. Backups do not include it | Delete the app |

## How QuietGPT uses your text

- **Chat replies.** QuietGPT answers with a language engine that is inside the app and runs on the Apple Neural Engine of your iPhone. The engine runs in the QuietGPT process, and it does not send your text anywhere.
- **Your files.** The app reads the files that you add and makes the index on your iPhone. When a chat message seems to be about your files, the app finds the related passages and gives them to the language engine on your iPhone, also without `@`. The answer shows the file and the page. The app does not send your files or the index anywhere on its own.
- **Chat web search.** The app searches the web for a message in three cases. You tap the globe before you send it. Or **Search the web automatically** is on, and the app decides on your iPhone that the message asks for current public facts, for example a price, the weather or a result, or asks for a search or an explanation of a public topic. Or that setting is on, and the first answer says that it has no access to current information. This setting is on by default. You can turn it off in Settings.
  - The app does not ask you to approve a search. It sends the text of that message, up to 400 characters, and can add the current year. It does not add your files.
  - For a long answer, the app makes more searches. Each one sends the question with the title of one section of the answer. The app opens some public pages from the results and the news articles directly, so their publishers can see the IP address of your connection. If a page does not open, the app sends its address to Parallel or Exa. For news, the app can also send the titles of the articles to a search service.
  - For a follow-up such as "tell me more", the app sends your earlier question or the headline that you ask about, because the follow-up has no topic. It does not send other parts of the chat.
  - For a question about statistics of a country, the app can ask the World Bank or Eurostat for the figures. It sends only the country and the type of figure. For a chart of another topic, the app writes two to four key words on your iPhone and sends them, with the country if your question has one, to Our World in Data.
  - For facts that do not change often, the app first sends key words to Wikipedia. If Wikipedia has no matching article, or if the question is about facts that change, such as prices or results, or asks for a reason, a comparison or advice, the text goes to a search service. The app asks Parallel first. If a service has reached its free limit or does not answer, the app sends the text to the next one: Exa, then You.com, then Firecrawl. The app uses their free search, without an account or a key. Parallel also gets a random number that changes each time the app starts. The app keeps recent results in memory for 15 minutes, so the same search is not sent again.
  - The app can also send key words from the message to Wikipedia and Wikidata. It does this first for questions about a population or about who holds an office, and when no search service can answer. If the message asks about news, the app first reads the public news feeds.
  - Automatic search does not start for messages that look personal, for many questions about health and other sensitive topics, for writing and translation tasks, for texts of 200 characters or more, or when you use a file or a connected tool. This check can make mistakes.
  - The answer is generated on your iPhone from the results. The privacy policies of [Parallel](https://parallel.ai/privacy-policy), [Exa](https://exa.ai/privacy-policy), [You.com](https://you.com/privacy), [Firecrawl](https://www.firecrawl.dev/privacy-policy) and [Wikimedia](https://foundation.wikimedia.org/wiki/Policy:Privacy_policy) apply to their services.
- **News questions.** When you ask for news in the chat, the app downloads public news feeds, for example El País and the BBC. This works without the globe. Your question is not sent to the publishers. If you ask about a place or a topic that the feeds do not cover well, and **Search the web automatically** is on or you tapped the globe, the app also sends the key words of the topic and the date to a search service. The publishers can see the IP address of your connection.
- **Workflows.** A scheduled workflow uses iOS local notifications, which QuietGPT creates on your iPhone. The notification shows the workflow name and no calendar or reminder content. Before the scheduled time, iOS can let the app download the public news feeds in the background and save the result. The publishers can see the IP address of your connection. For a news topic, the app can also send the topic and the date to a search service. A request that you write yourself runs as a chat message when you open it. **My day** reads your events and reminders only while the app is open.
- **Optional connected tools.** The plug contacts the MCP server you configure to list its tools. When you allow a call, QuietGPT sends the displayed arguments to that server. The server may contact other services to do the requested work. QuietGPT generates the answer on your iPhone from the returned results. When you search for apps, the app sends the words of your search to the public MCP registry at `registry.modelcontextprotocol.io`.
- **Rewrites, and chat replies while the engine gets ready.** The keyboard rewrites text with Apple Foundation Models, a system framework of iOS that does this work on your iPhone. The chat also uses it the first time the chat engine gets ready, or if the engine cannot start. QuietGPT does not send your text to a server. Apple's system service runs outside QuietGPT, so QuietGPT cannot measure its network use. Apple's terms and its [privacy policy](https://www.apple.com/legal/privacy/) apply to iOS and Apple Intelligence.
- **Keyboard.** The keyboard does not ask for full access. It reads the text near the cursor for typing functions, for example automatic capitals and the double-space period. When you start a rewrite, it reads the selected text or the text in the field. It does not save this text to storage or send it to a server. It keeps the last rewrite in memory for undo.
- **Style packs.** A style pack leaves your iPhone only when you send it. It has your rules and styles, and it does not have your people.

## Other iPhone functions

- **Face ID.** iOS does the check. QuietGPT receives only the result. QuietGPT never receives your face data.
- **Motion.** The live background uses the motion sensors of the iPhone to follow gravity. QuietGPT does not save this data.

## Data from Apple

Apple can give app developers App Store data, for example download counts. If you agree to share analytics with app developers in iOS Settings, Apple can also give developers crash data and usage data. This data does not identify you to the developer of QuietGPT. QuietGPT itself does not include analytics or crash reporting.

## Sharing and sale

The developer of QuietGPT does not sell or share your data, and does not use it for tracking or advertising, because the developer does not receive it.

## Children

QuietGPT does not knowingly collect data from any person, including children.

## Your rights

The developer does not keep your data, so the developer cannot read, send or remove it for you. You control the data on your iPhone with the steps above. To remove all of it, delete the app.

## Changes

If this policy changes, the new version will be at this address with a new effective date. The history of this file shows each change.

## Contact

Open an [issue](https://github.com/pdsdm/QuietGPT/issues) on GitHub. An issue is public, so do not include personal data in it.

---

# Política de privacidad de QuietGPT

Fecha de entrada en vigor: 26 de diciembre de 2026

Esta es una traducción de la política en inglés.

QuietGPT es una app para iPhone con un teclado y un chat. La publica el desarrollador `pdsdm`.

## Resumen

El desarrollador de QuietGPT no recoge tus datos. QuietGPT no tiene cuentas, servidores, analíticas ni anuncios. Tu historial de chat y los ajustes se quedan en tu iPhone. La búsqueda web envía palabras clave a Wikipedia, o tu pregunta a un buscador: Parallel, Exa, You.com o Firecrawl. No necesita cuenta ni clave. Puede empezar automáticamente con preguntas sobre datos, con noticias y con preguntas que piden una explicación, y puedes desactivarlo. Los archivos de lenguaje LFM3 de Liquid AI, los archivos de búsqueda Granite de IBM y el tokenizador de llama.cpp funcionan en tu iPhone.

## Datos que se quedan en tu iPhone

| Datos | Dónde se quedan | Cómo eliminarlos |
|---|---|---|
| Chats | Una carpeta privada de la app, con la protección de archivos de iOS. Las copias de iCloud y del ordenador no la incluyen | **Eliminar todos los datos** en Ajustes, o elimina el chat |
| Archivos que añades y el índice que encuentra texto en ellos por su significado. El índice contiene fragmentos de los archivos y números que la app calcula a partir de ellos | Una carpeta privada de la app, con la protección de archivos de iOS. Las copias no la incluyen | Elimina el archivo en la pestaña Archivos, o usa **Eliminar todos los datos** |
| Rutinas y sus resultados de noticias guardados | Una carpeta privada de la app que la app puede leer tras el primer desbloqueo del iPhone. Las copias no la incluyen | Elimina la rutina, o usa **Eliminar todos los datos** |
| Reglas, estilos, personas y ajustes del teclado | Una carpeta que comparten la app y el teclado. Las copias no incluyen su archivo de ajustes | **Eliminar todos los datos** en Ajustes |
| Emojis recientes e idioma del teclado | El almacenamiento propio del teclado | Elimina la app |
| Contadores de red: bytes enviados y conexiones abiertas por QuietGPT | La carpeta que comparten la app y el teclado. Solo son números | Elimina la app |
| Dirección y token de acceso del conector MCP opcional | Llavero de este iPhone | Quita el conector en el chat o usa **Eliminar todos los datos** |
| Claves e inicios de sesión opcionales de las apps instaladas | Llavero de este iPhone. Cada una solo se envía a su servidor | Quita la app o usa **Eliminar todos los datos** |
| Archivos preparados del motor del chat. iOS los crea a partir de los archivos de la app la primera vez que se abre el chat. No contienen ningún texto tuyo | Una carpeta privada de la app. Las copias no la incluyen | Elimina la app |

## Cómo usa QuietGPT tus textos

- **Respuestas del chat.** QuietGPT responde con un motor de lenguaje que está dentro de la app y funciona en el Apple Neural Engine de tu iPhone. El motor funciona en el proceso de QuietGPT y no envía tu texto a ningún sitio.
- **Tus archivos.** La app lee los archivos que añades y crea el índice en tu iPhone. Cuando un mensaje del chat parece tratar de tus archivos, la app busca los fragmentos relacionados y se los da al motor de lenguaje de tu iPhone, también sin `@`. La respuesta muestra el archivo y la página. La app no envía tus archivos ni el índice a ningún sitio por su cuenta.
- **Búsqueda web en el chat.** La app busca en internet para un mensaje en dos casos. Tocas el globo antes de enviarlo. O **Buscar en internet automáticamente** está activado y la app decide en tu iPhone que el mensaje pide datos públicos actuales, por ejemplo un precio, el tiempo o un resultado, o pide una búsqueda o la explicación de un tema público. Este ajuste está activado por defecto. Puedes desactivarlo en Ajustes.
  - La app no te pide que apruebes una búsqueda. Envía el texto de ese mensaje, hasta 400 caracteres, y puede añadir el año actual. No añade tus archivos.
  - Para una respuesta larga, la app hace más búsquedas. Cada una envía la pregunta con el título de una sección de la respuesta. La app abre directamente algunas páginas públicas de los resultados y los artículos de noticias, así que sus editores pueden ver la dirección IP de tu conexión. Si una página no se abre, la app envía su dirección a Parallel o a Exa. Para las noticias, la app también puede enviar los títulos de los artículos a un buscador.
  - Si pides más sobre lo anterior, por ejemplo "dame más información", la app envía tu pregunta anterior o el titular por el que preguntas, porque ese mensaje no dice el tema. No envía otras partes del chat.
  - Para una pregunta sobre estadísticas de un país, la app puede pedir los datos al Banco Mundial o a Eurostat. Envía solo el país y el tipo de dato. Para un gráfico de otro tema, tu iPhone escribe de dos a cuatro palabras clave y la app las envía a Our World in Data, con el país si tu pregunta tiene uno.
  - Para datos que no cambian a menudo, la app envía primero palabras clave a Wikipedia. Si Wikipedia no tiene un artículo que coincida, o si la pregunta es sobre datos que cambian, como precios o resultados, o pide un motivo, una comparación o un consejo, el texto va a un buscador. La app pregunta primero a Parallel. Si un buscador ha llegado a su límite gratuito o no responde, la app envía el texto al siguiente: Exa, después You.com y después Firecrawl. La app usa su búsqueda gratuita, sin cuenta ni clave. Parallel recibe también un número aleatorio que cambia cada vez que se abre la app. La app guarda los resultados recientes en memoria durante 15 minutos, así que no envía dos veces la misma búsqueda.
  - La app también puede enviar palabras clave del mensaje a Wikipedia y Wikidata. Lo hace primero con preguntas sobre una población o sobre quién ocupa un cargo, y cuando ningún buscador puede responder. Si el mensaje pregunta por noticias, la app lee primero los canales públicos de noticias.
  - La búsqueda automática no empieza con mensajes que parecen personales, con muchas preguntas sobre salud y otros temas delicados, con tareas de escritura y traducción, con textos de 200 caracteres o más, ni cuando usas un archivo o una herramienta conectada. Esta comprobación puede equivocarse.
  - Tu iPhone genera la respuesta con los resultados. Cada servicio está sujeto a su política de privacidad: [Parallel](https://parallel.ai/privacy-policy), [Exa](https://exa.ai/privacy-policy), [You.com](https://you.com/privacy), [Firecrawl](https://www.firecrawl.dev/privacy-policy) y [Wikimedia](https://foundation.wikimedia.org/wiki/Policy:Privacy_policy).
- **Preguntas sobre noticias.** Cuando pides noticias en el chat, la app descarga canales públicos de noticias, por ejemplo los de El País y la BBC. Funciona sin activar el globo. Tu pregunta no se envía a los medios. Los medios pueden ver la dirección IP de tu conexión.
- **Rutinas.** Una rutina programada usa las notificaciones locales de iOS, que QuietGPT crea en tu iPhone. La notificación muestra el nombre de la rutina y ningún contenido del calendario ni de los recordatorios. Antes de la hora programada, iOS puede permitir que la app descargue los canales públicos de noticias en segundo plano y guarde el resultado. Los medios pueden ver la dirección IP de tu conexión. **Mi día** lee tus eventos y recordatorios solo con la app abierta.
- **Herramientas conectadas opcionales.** El enchufe consulta las herramientas del servidor MCP que configures. Si apruebas una llamada, QuietGPT envía los argumentos que ves en pantalla a ese servidor. El servidor puede contactar otros servicios para realizar el trabajo. Tu iPhone genera la respuesta a partir de los resultados. Cuando buscas apps, la app envía las palabras de tu búsqueda al registro público de MCP en `registry.modelcontextprotocol.io`.
- **Reescrituras, y respuestas del chat mientras el motor se prepara.** El teclado reescribe el texto con Apple Foundation Models, un framework del sistema iOS que hace este trabajo en tu iPhone. El chat también lo usa la primera vez que el motor del chat se prepara, o si el motor no puede arrancar. QuietGPT no envía tu texto a ningún servidor. El servicio del sistema de Apple funciona fuera de QuietGPT, por lo que QuietGPT no puede medir su uso de la red. Los términos de Apple y su [política de privacidad](https://www.apple.com/legal/privacy/) se aplican a iOS y a Apple Intelligence.
- **Teclado.** El teclado no pide acceso total. Lee el texto cercano al cursor para funciones de escritura, por ejemplo las mayúsculas automáticas y el punto con doble espacio. Cuando empiezas una reescritura, lee el texto seleccionado o el texto del campo. No guarda este texto en el almacenamiento ni lo envía a ningún servidor. Conserva la última reescritura en la memoria para poder deshacerla.
- **Paquetes de estilos.** Un paquete sale de tu iPhone solo cuando lo envías. Contiene tus reglas y estilos, y no contiene tus personas.

## Otras funciones del iPhone

- **Face ID.** iOS hace la comprobación. QuietGPT solo recibe el resultado y nunca recibe los datos de tu cara.
- **Movimiento.** El fondo animado usa los sensores de movimiento del iPhone para seguir la gravedad. QuietGPT no guarda estos datos.

## Datos de Apple

Apple puede dar a los desarrolladores datos de la App Store, por ejemplo el número de descargas. Si aceptas compartir análisis con los desarrolladores en los Ajustes de iOS, Apple también puede darles datos de fallos y de uso. Estos datos no te identifican ante el desarrollador de QuietGPT. QuietGPT no incluye analíticas ni informes de fallos propios.

## Venta y uso compartido

El desarrollador de QuietGPT no vende ni comparte tus datos, y no los usa para seguimiento ni publicidad, porque no los recibe.

## Menores

QuietGPT no recoge a sabiendas datos de ninguna persona, incluidos los menores.

## Tus derechos

El desarrollador no guarda tus datos, por lo que no puede leerlos, enviarlos ni eliminarlos por ti. Tú controlas los datos de tu iPhone con los pasos anteriores. Para eliminarlos todos, elimina la app.

## Cambios

Si esta política cambia, la nueva versión estará en esta dirección con una nueva fecha de entrada en vigor. El historial de este archivo muestra cada cambio.

## Contacto

Abre una [incidencia](https://github.com/pdsdm/QuietGPT/issues) en GitHub. Las incidencias son públicas, así que no incluyas datos personales.
