import Foundation

/// Small pictures for words that have an obvious one.
/// Most words must have none, so a picture stays special. Leave out words that mean something else in another
/// language we cover ("sol", "mar", "din"), and anything religious, political, violent or sexual.
/// Scenes draw a symbol in one flat color, which turns some of them ("face.smiling", "iphone") into plain blobs.
enum LyricSymbols {
    struct Picture {
        let symbol: String
        /// Words with a space between them. Latin words are written without accents.
        let english: String
        var punjabiAndHindi = ""
        var spanish = ""

        var words: [String] { [english, punjabiAndHindi, spanish].flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) } }
    }

    static func symbol(for word: String) -> String? {
        let key = normalized(word)
        if let found = symbolByWord[key] { return found }
        // Singers drop the g: dancin', cryin'. Short words are left alone, because "sin" is not "sing".
        guard key.count >= 5, key.hasSuffix("in") else { return nil }
        return symbolByWord[key + "g"]
    }

    /// Lower case, no quotes or punctuation around it, no 's, and no accents on Latin letters.
    static func normalized(_ word: String) -> String {
        let plain = word.precomposedStringWithCanonicalMapping.lowercased()
        var key = trimmed(plain)
        for ending in ["'s", "\u{2019}s"] where key.hasSuffix(ending) { key = trimmed(String(key.dropLast(ending.count))) }
        // Vowel signs in Indian scripts count as marks too, and removing them would ruin the word.
        guard let first = key.unicodeScalars.first, isLatin(first) else { return key }
        return key.folding(options: .diacriticInsensitive, locale: nil)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }

    private static func isLatin(_ letter: Unicode.Scalar) -> Bool {
        letter.value < 0x0250 || (0x1E00...0x1EFF).contains(letter.value)
    }

    /// If a word is listed twice by mistake the first picture wins, instead of a crash.
    private static let symbolByWord = Dictionary(
        pictures.flatMap { picture in picture.words.map { (normalized($0), picture.symbol) } },
        uniquingKeysWith: { first, _ in first }
    )

    static let pictures = feelings + sky + nature + places + people + music + things

    // MARK: - Feelings

    private static let feelings = [
        Picture(
            symbol: "heart.fill",
            english: "love loves loved loving lover lovers heart hearts sweetheart valentine romance",
            punjabiAndHindi: """
            dil dilaan pyaar pyar piyar ishq ishqe mohabbat muhabbat mohabbatein ਦਿਲ ਦਿਲਾਂ ਪਿਆਰ ਇਸ਼ਕ ਮੁਹੱਬਤ \
            दिल दिलों प्यार इश्क़ इश्क मोहब्बत मुहब्बत
            """,
            spanish: "corazon corazones amor amores"
        ),
        Picture(symbol: "heart.slash.fill", english: "heartbreak heartbreaks heartbroken heartbreaker"),
        Picture(symbol: "waveform.path.ecg", english: "heartbeat heartbeats pulse", punjabiAndHindi: "dhadkan dhadkanein ਧੜਕਣ धड़कन धड़कनें"),
        Picture(symbol: "infinity", english: "forever eternity eternal infinity endless", punjabiAndHindi: "hamesha hameshaan ਹਮੇਸ਼ਾ हमेशा", spanish: "siempre"),
        Picture(
            symbol: "face.smiling.fill",
            english: "smile smiles smiled smiling laugh laughing laughter happy happiness",
            punjabiAndHindi: "muskaan haasa khushiyan khushiyaan ਹਾਸਾ ਖੁਸ਼ੀ ਖ਼ੁਸ਼ੀ मुस्कान हँसी खुशी ख़ुशी",
            spanish: "sonrisa sonrisas"
        ),
        Picture(
            symbol: "moon.zzz.fill",
            english: "sleep sleeping asleep slept sleepless sleepy lullaby goodnight",
            punjabiAndHindi: "neend neendan neendran neendein ਨੀਂਦ ਨੀਂਦਰ ਨੀਂਦਾਂ नींद नींदें",
            spanish: "dormir durmiendo"
        ),
        Picture(
            symbol: "cloud.moon.fill",
            english: "dream dreams dreaming dreamed dreamt dreamer dreamers daydream daydreaming",
            punjabiAndHindi: "sapna sapne sapno sapnon supna supne khwab khwaab khaab ਸੁਪਨਾ ਸੁਪਨੇ ਖ਼ਵਾਬ ਖ਼ਾਬ सपना सपने सपनों ख़्वाब ख्वाब",
            spanish: "sueno suenos sonar sonando"
        )
    ]

    // MARK: - Sky and weather

    private static let sky = [
        Picture(
            symbol: "sun.max.fill",
            english: "sun sunshine sunlight sunny summer summertime",
            punjabiAndHindi: "suraj sooraj dhup dhoop ਸੂਰਜ ਧੁੱਪ सूरज धूप",
            spanish: "verano"
        ),
        Picture(symbol: "sunrise.fill", english: "sunrise morning mornings dawn daylight", punjabiAndHindi: "subah savera sawera ਸਵੇਰ ਸਵੇਰਾ सुबह सवेरा", spanish: "amanecer"),
        Picture(symbol: "sunset.fill", english: "sunset sunsets sundown dusk", punjabiAndHindi: "shaam shaamein ਸ਼ਾਮ शाम शामें", spanish: "atardecer"),
        Picture(symbol: "moon.fill", english: "moon moons moonlight", punjabiAndHindi: "chann chand chaand chandni chaandni ਚੰਨ ਚਾਂਦ ਚਾਨਣੀ चाँद चांद चाँदनी चांदनी", spanish: "luna"),
        Picture(
            symbol: "moon.stars.fill",
            english: "night nights tonight midnight nighttime",
            punjabiAndHindi: "raat raati raatan raataan raatein raaton ਰਾਤ ਰਾਤਾਂ ਰਾਤੀਂ रात रातें रातों",
            spanish: "noche noches medianoche"
        ),
        Picture(
            symbol: "star.fill",
            english: "star stars starlight starry superstar superstars famous",
            punjabiAndHindi: "taara taare tare taareyan sitara sitare sitaare ਤਾਰਾ ਤਾਰੇ ਤਾਰਿਆਂ ਸਿਤਾਰੇ तारा तारे तारों सितारा सितारे",
            spanish: "estrella estrellas"
        ),
        Picture(
            symbol: "sparkles",
            english: "shine shines shining sparkle sparkles sparkling glitter glow glowing gold golden stardust galaxy",
            punjabiAndHindi: "sona jugnu chamak ਸੋਨਾ ਜੁਗਨੂੰ ਚਮਕ जुगनू चमक",
            spanish: "brillar brilla brillando oro"
        ),
        Picture(symbol: "fireworks", english: "firework fireworks"),
        Picture(symbol: "cloud.sun.fill", english: "sky skies", punjabiAndHindi: "asmaan asman aasmaan aasman ambar ambran ਅਸਮਾਨ ਅੰਬਰ ਅੰਬਰਾਂ आसमान आसमाँ आसमां अंबर", spanish: "cielo cielos"),
        Picture(symbol: "cloud.fill", english: "cloud clouds cloudy", punjabiAndHindi: "badal baadal ਬੱਦਲ बादल", spanish: "nube nubes"),
        Picture(
            symbol: "cloud.rain.fill",
            english: "rain rains raining rainy raindrop raindrops",
            punjabiAndHindi: """
            barsaat barsaatein baarish barish baarishan baarishein meenh saawan sawan ਮੀਂਹ ਬਾਰਿਸ਼ ਬਰਸਾਤ ਸਾਵਣ \
            बारिश बारिशें बरसात सावन
            """,
            spanish: "lluvia"
        ),
        Picture(symbol: "cloud.bolt.rain.fill", english: "storm storms stormy", punjabiAndHindi: "toofan toofaan ਤੂਫ਼ਾਨ ਤੂਫਾਨ तूफ़ान तूफान", spanish: "tormenta"),
        Picture(symbol: "bolt.fill", english: "lightning thunder electric electricity", punjabiAndHindi: "bijli bijlee ਬਿਜਲੀ बिजली", spanish: "trueno relampago"),
        Picture(symbol: "tornado", english: "tornado hurricane"),
        Picture(symbol: "wind", english: "wind winds windy breeze", punjabiAndHindi: "hawa hawaa hawaan hawaein hawayein ਹਵਾ ਹਵਾਵਾਂ हवा हवाएँ हवाएं हवाओं", spanish: "viento"),
        Picture(
            symbol: "snowflake",
            english: "snow snowing snowflake snowflakes ice icy frozen freeze freezing frost cold colder winter",
            punjabiAndHindi: "baraf ਬਰਫ਼ ਬਰਫ बर्फ़ बर्फ",
            spanish: "nieve invierno frio"
        ),
        Picture(symbol: "rainbow", english: "rainbow rainbows"),
        Picture(symbol: "umbrella.fill", english: "umbrella umbrellas", punjabiAndHindi: "ਛਤਰੀ छतरी")
    ]

    // MARK: - Nature

    private static let nature = [
        Picture(symbol: "flame.fill", english: "fire fires flame flames burn burns burning burned burnt blaze heat", punjabiAndHindi: "agg aag ਅੱਗ आग", spanish: "fuego"),
        Picture(
            symbol: "water.waves",
            english: "ocean oceans sea seas wave waves river rivers",
            punjabiAndHindi: """
            dariya dariyaa samundar samandar lehar lehrein lehraan nadi nadiya ਦਰਿਆ ਸਮੁੰਦਰ ਲਹਿਰ ਲਹਿਰਾਂ ਨਦੀ \
            दरिया समंदर समुंदर लहर लहरें नदी
            """,
            spanish: "oceano olas"
        ),
        Picture(
            symbol: "drop.fill",
            english: "water tear tears teardrop teardrops cry cries cried crying",
            punjabiAndHindi: "paani pani hanju hanjhu aansu aansoo ਪਾਣੀ ਹੰਝੂ पानी आँसू आंसू",
            spanish: "agua lagrima lagrimas llorar llorando"
        ),
        Picture(symbol: "beach.umbrella.fill", english: "beach beaches island islands", spanish: "playa isla"),
        Picture(
            symbol: "camera.macro",
            english: "flower flowers rose roses bloom blooming blossom garden",
            punjabiAndHindi: "phull phool phul phoolon gulab gulaab ਫੁੱਲ ਫੁੱਲਾਂ ਗੁਲਾਬ फूल फूलों गुलाब",
            spanish: "flor flores rosa rosas"
        ),
        Picture(symbol: "tree.fill", english: "tree trees forest", punjabiAndHindi: "ਰੁੱਖ पेड़", spanish: "arbol bosque"),
        Picture(symbol: "leaf.fill", english: "leaf autumn"),
        Picture(symbol: "mountain.2.fill", english: "mountain mountains", punjabiAndHindi: "pahad pahaad ਪਹਾੜ पहाड़", spanish: "montana montanas"),
        Picture(symbol: "globe.americas.fill", english: "world worlds earth planet", punjabiAndHindi: "duniya duniyaa dharti ਦੁਨੀਆ ਦੁਨੀਆਂ ਧਰਤੀ दुनिया धरती", spanish: "mundo tierra"),
        Picture(
            symbol: "bird.fill",
            english: "bird birds wing wings fly flying flies flew",
            punjabiAndHindi: "panchi panchhi parinda parinde udaan ਪੰਛੀ ਪਰਿੰਦੇ ਉਡਾਣ पंछी परिंदा परिंदे उड़ान",
            spanish: "volar vuela volando pajaro alas"
        ),
        Picture(symbol: "fish.fill", english: "fish fishes"),
        Picture(symbol: "dog.fill", english: "puppy hound"),
        Picture(symbol: "cat.fill", english: "cat cats kitten")
    ]

    // MARK: - Places and travel

    private static let places = [
        Picture(symbol: "house.fill", english: "home homes house houses", punjabiAndHindi: "ghar gharan ਘਰ ਘਰਾਂ घर", spanish: "casa hogar"),
        Picture(symbol: "building.2.fill", english: "city cities town downtown skyline", punjabiAndHindi: "sheher shehar shahar ਸ਼ਹਿਰ शहर", spanish: "ciudad"),
        Picture(symbol: "door.left.hand.closed", english: "door doors doorstep doorway", punjabiAndHindi: "darwaza darwaaza buha ਦਰਵਾਜ਼ਾ ਬੂਹਾ दरवाज़ा दरवाजा", spanish: "puerta puertas"),
        Picture(symbol: "bed.double.fill", english: "bed beds bedroom pillow", punjabiAndHindi: "ਬਿਸਤਰਾ बिस्तर", spanish: "cama"),
        Picture(symbol: "stairs", english: "stairs stairway staircase"),
        Picture(
            symbol: "road.lanes",
            english: "road roads highway highways street streets avenue",
            punjabiAndHindi: "raasta raaste raah raahan raahein raahon sadak ਰਾਹ ਰਾਹਾਂ ਰਸਤਾ ਸੜਕ रास्ता रास्ते राह राहें राहों सड़क",
            spanish: "camino calle calles carretera"
        ),
        Picture(symbol: "car.side.fill", english: "car cars cadillac chevy lambo", punjabiAndHindi: "gaddi gaddiyan gaadi ਗੱਡੀ ਗੱਡੀਆਂ गाड़ी", spanish: "coche carro"),
        Picture(symbol: "steeringwheel", english: "drive drives driving drove driver"),
        Picture(symbol: "airplane", english: "plane planes airplane airplanes jet jets airport", punjabiAndHindi: "jahaaz ਜਹਾਜ਼ ਜਹਾਜ", spanish: "avion"),
        Picture(symbol: "tram.fill", english: "train trains subway", punjabiAndHindi: "ਰੇਲ", spanish: "tren"),
        Picture(symbol: "sailboat.fill", english: "boat boats sail sailing sailor", punjabiAndHindi: "kashti ਕਿਸ਼ਤੀ कश्ती", spanish: "barco"),
        Picture(symbol: "bicycle", english: "bicycle bike bikes"),
        Picture(symbol: "suitcase.fill", english: "suitcase suitcases luggage", spanish: "maleta maletas"),
        Picture(symbol: "map.fill", english: "map maps")
    ]

    // MARK: - People

    private static let people = [
        Picture(
            symbol: "eye.fill",
            english: "eye eyes look looks looking looked see sees seeing seen",
            punjabiAndHindi: """
            akh akhan akhaan akhiyan akhiyaan ankhiyan ankhiyaan aankh aankhein aankhen aankhon nain naina nigahein nigaahein \
            ਅੱਖ ਅੱਖਾਂ ਅੱਖੀਆਂ ਨੈਣ ਨੈਣਾਂ आँख आँखें आँखों आंख आंखें आंखों नैन नैना निगाहें
            """,
            spanish: "ojos mirada"
        ),
        Picture(symbol: "ear.fill", english: "ear ears listen listening"),
        Picture(symbol: "mouth.fill", english: "kiss kisses kissed kissing lips lipstick", spanish: "beso besos labios"),
        Picture(symbol: "hand.raised.fill", english: "hand hands", punjabiAndHindi: "haath hathaan ਹੱਥ ਹੱਥਾਂ हाथ हाथों", spanish: "mano manos"),
        Picture(symbol: "hands.clap.fill", english: "clap claps clapping applause", punjabiAndHindi: "ਤਾੜੀ ਤਾੜੀਆਂ ताली तालियाँ"),
        Picture(symbol: "hand.wave.fill", english: "hello goodbye goodbyes bye farewell", punjabiAndHindi: "alvida ਅਲਵਿਦਾ अलविदा", spanish: "hola adios"),
        Picture(
            symbol: "crown.fill",
            english: "crown crowns king kings queen queens royal royalty prince princess",
            punjabiAndHindi: "raja rani raani maharani ਰਾਜਾ ਰਾਣੀ ਤਾਜ राजा रानी ताज",
            spanish: "corona rey reina princesa"
        ),
        Picture(symbol: "person.2.fill", english: "friend friends", punjabiAndHindi: "dost dosti ਦੋਸਤ ਦੋਸਤੀ दोस्त दोस्ती", spanish: "amigo amigos amiga amigas"),
        Picture(symbol: "figure.run", english: "run runs running runaway", spanish: "correr corriendo"),
        Picture(symbol: "figure.walk", english: "walk walks walked walking", spanish: "caminar caminando"),
        Picture(symbol: "figure.pool.swim", english: "swim swimming"),
        Picture(symbol: "shoeprints.fill", english: "footsteps footprints")
    ]

    // MARK: - Music and parties

    private static let music = [
        Picture(
            symbol: "music.note",
            english: "music song songs melody melodies tune tunes harmony",
            punjabiAndHindi: "geet geetan gaana gaane sangeet ਗੀਤ ਗੀਤਾਂ ਗਾਣਾ ਗਾਣੇ ਸੰਗੀਤ गीत गाना गाने संगीत",
            spanish: "musica cancion canciones"
        ),
        Picture(symbol: "music.mic", english: "sing sings singing sang singer microphone mic", spanish: "cantar canta cantando"),
        Picture(
            symbol: "figure.dance",
            english: "dance dances danced dancing dancer dancers dancefloor disco",
            punjabiAndHindi: "nach nachna nachdi nachde nachle nachan naach ਨੱਚ ਨੱਚਣਾ ਨੱਚਦੀ ਨੱਚਦੇ नाच नाचना नाचे",
            spanish: "bailar baila bailando bailamos baile"
        ),
        Picture(symbol: "waveform", english: "beat beats rhythm sound sounds voice voices echo echoes", punjabiAndHindi: "awaaz aawaz awaz ਆਵਾਜ਼ ਆਵਾਜ आवाज़ आवाज", spanish: "ritmo voz"),
        Picture(symbol: "radio.fill", english: "radio stereo"),
        Picture(symbol: "headphones", english: "headphones"),
        Picture(symbol: "guitars.fill", english: "guitar guitars", spanish: "guitarra"),
        Picture(symbol: "pianokeys", english: "piano"),
        Picture(symbol: "speaker.wave.3.fill", english: "loud louder speaker speakers"),
        Picture(symbol: "speaker.slash.fill", english: "silence silent", punjabiAndHindi: "khamoshi ਖ਼ਾਮੋਸ਼ੀ ख़ामोशी खामोशी", spanish: "silencio"),
        Picture(symbol: "party.popper.fill", english: "party parties partying celebrate celebration", spanish: "fiesta fiestas"),
        Picture(symbol: "balloon.2.fill", english: "balloon balloons"),
        Picture(symbol: "birthday.cake.fill", english: "birthday birthdays cake", spanish: "cumpleanos"),
        Picture(symbol: "gift.fill", english: "gift gifts", spanish: "regalo"),
        Picture(symbol: "wineglass.fill", english: "drink drinks drinking wine champagne whiskey", punjabiAndHindi: "sharab sharaab daru daaru ਸ਼ਰਾਬ ਦਾਰੂ शराब", spanish: "tequila"),
        Picture(symbol: "cup.and.saucer.fill", english: "coffee tea", punjabiAndHindi: "chai चाय", spanish: "cafe")
    ]

    // MARK: - Things

    private static let things = [
        Picture(
            symbol: "clock.fill",
            english: "time clock clocks hour hours minute minutes",
            punjabiAndHindi: "waqt vaqt ghadi ਵਕਤ ਸਮਾਂ ਘੜੀ वक़्त वक्त समय घड़ी",
            spanish: "tiempo reloj hora horas"
        ),
        Picture(symbol: "hourglass", english: "wait waits waited waiting", punjabiAndHindi: "intezaar intezar udeek udeekan ਇੰਤਜ਼ਾਰ ਉਡੀਕ इंतज़ार इंतजार", spanish: "esperar esperando"),
        Picture(symbol: "lightbulb.max.fill", english: "light lights", spanish: "luz luces"),
        Picture(symbol: "suit.diamond.fill", english: "diamond diamonds", punjabiAndHindi: "heera heere ਹੀਰਾ ਹੀਰੇ हीरा हीरे", spanish: "diamante diamantes"),
        Picture(symbol: "dollarsign", english: "money cash dollar dollars rich", punjabiAndHindi: "paisa paise ਪੈਸਾ ਪੈਸੇ पैसा पैसे", spanish: "dinero"),
        Picture(symbol: "key.fill", english: "key keys", punjabiAndHindi: "chabi chaabi ਚਾਬੀ चाबी", spanish: "llave llaves"),
        Picture(symbol: "lock.fill", english: "lock locks locked secret secrets", punjabiAndHindi: "taala ਤਾਲਾ ताला", spanish: "secreto secretos"),
        Picture(symbol: "phone.fill", english: "phone phones telephone call calls called calling", punjabiAndHindi: "ਫੋਨ ਫ਼ੋਨ फ़ोन फोन", spanish: "telefono"),
        Picture(symbol: "message.fill", english: "text texts texting message messages", spanish: "mensaje mensajes"),
        Picture(symbol: "envelope.fill", english: "letter letters", punjabiAndHindi: "chitthi ਚਿੱਠੀ चिट्ठी ख़त", spanish: "carta cartas"),
        Picture(symbol: "camera.fill", english: "camera cameras"),
        Picture(symbol: "photo.fill", english: "picture pictures photo photos photograph photographs polaroid", punjabiAndHindi: "tasveer tasveeran tasveerein ਤਸਵੀਰ ਤਸਵੀਰਾਂ तस्वीर तस्वीरें", spanish: "foto fotos"),
        Picture(symbol: "movieclapper.fill", english: "movie movies film films hollywood", spanish: "pelicula"),
        Picture(symbol: "book.fill", english: "book books story stories", punjabiAndHindi: "kitab kitaab kahani kahaani ਕਿਤਾਬ ਕਹਾਣੀ किताब कहानी", spanish: "libro historia"),
        Picture(symbol: "pencil", english: "write writes writing wrote written", spanish: "escribir"),
        Picture(symbol: "paintpalette.fill", english: "color colors colour colours paint painted painting", punjabiAndHindi: "ਰੰਗ रंग", spanish: "colores"),
        Picture(symbol: "wand.and.stars", english: "magic magical", punjabiAndHindi: "jaadu jadu ਜਾਦੂ जादू", spanish: "magia"),
        Picture(symbol: "theatermasks.fill", english: "mask masks masquerade", spanish: "mascara"),
        Picture(symbol: "sunglasses.fill", english: "sunglasses"),
        Picture(symbol: "shoe.2.fill", english: "shoes sneakers", spanish: "zapatos"),
        Picture(symbol: "dice.fill", english: "dice gamble gambling"),
        Picture(symbol: "trophy.fill", english: "trophy winner winners champion champions"),
        Picture(symbol: "bell.fill", english: "bell bells", spanish: "campana campanas")
    ]
}
