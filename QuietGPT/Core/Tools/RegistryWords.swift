import Foundation

nonisolated enum RegistryWords {
    private static let english: [String: String] = [
        "tiempo": "weather", "temps": "weather", "clima": "weather", "meteo": "weather", "meteorologia": "weather",
        "tren": "trains", "trenes": "trains", "trens": "trains",
        "vuelo": "flights", "vuelos": "flights", "vol": "flights", "vols": "flights",
        "mapa": "maps", "mapas": "maps", "mapes": "maps",
        "receta": "recipes", "recetas": "recipes", "recepta": "recipes", "receptes": "recipes",
        "finanzas": "finance", "finances": "finance", "bolsa": "stocks", "borsa": "stocks", "acciones": "stocks", "accions": "stocks",
        "dinero": "money", "diners": "money", "moneda": "currency", "divisas": "currency", "divises": "currency",
        "impuestos": "tax", "impostos": "tax",
        "calendario": "calendar", "calendari": "calendar",
        "correo": "mail", "correu": "mail",
        "musica": "music",
        "traducir": "translate", "traductor": "translate", "traduccion": "translate", "traduir": "translate", "traduccio": "translate",
        "noticia": "news", "noticias": "news", "noticies": "news",
        "deporte": "sports", "deportes": "sports", "esport": "sports", "esports": "sports",
        "nota": "notes", "notas": "notes",
        "tarea": "tasks", "tareas": "tasks", "tasca": "tasks", "tasques": "tasks",
        "libro": "books", "libros": "books", "llibre": "books", "llibres": "books",
        "pelicula": "movies", "peliculas": "movies", "pellicula": "movies", "pellicules": "movies",
        "viaje": "travel", "viajes": "travel", "viatge": "travel", "viatges": "travel",
        "hoteles": "hotel", "hotels": "hotel",
        "imagen": "image", "imagenes": "image", "imatge": "image", "imatges": "image",
        "documento": "docs", "documentos": "docs", "document": "docs", "documents": "docs",
        "salud": "health", "salut": "health",
        "codigo": "code", "codi": "code",
        "buscar": "search", "busqueda": "search", "cercar": "search", "cerca": "search",
        "calculadora": "calculator",
        "trabajo": "jobs", "empleo": "jobs", "feina": "jobs",
    ]

    private static let small: Set<String> = [
        "a", "al", "amb", "an", "and", "app", "apps", "com", "con", "de", "del", "el", "els", "en", "find", "for", "i", "in", "is", "la", "las",
        "les", "los", "mcp", "me", "mi", "mis", "my", "of", "on", "per", "para", "por", "que", "server", "servidor", "the", "to",
        "un", "una", "what", "with", "y",
    ]

    static func words(_ text: String) -> [String] {
        ToolRouter.normalized(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func meaningful(_ text: String) -> [String] {
        let all = words(text)
        let kept = all.filter { !small.contains($0) }
        return kept.isEmpty ? all : kept
    }

    static func translated(_ word: String) -> String { english[word] ?? word }

    static func matches(_ query: String, in text: String) -> Bool {
        let targets = words(text).flatMap { [$0, translated($0)] }
        return meaningful(query).contains { word in
            word.count > 2 && targets.contains { $0.hasPrefix(word) || $0.hasPrefix(translated(word)) }
        }
    }
}
