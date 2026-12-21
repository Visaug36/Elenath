// The benchmark's questions. `RetrievalBenchmarkTests` checks that every answer is there, that each level is the one
// the words give, and that the unrelated questions share no word with the library.

extension RetrievalBenchmark {
    /// Questions about the notes and files of the benchmark's library, each with its answers and its level: asked
    /// from everywhere, or from inside the sealed space for those about it. Invented, like the library.
    public static let questions: [Question] = [
        // Physics
        Question("Is it legit to sum a distance and a duration?", .hard, "Lecture 1 notes"),
        Question("Rules for rounding a calculated result", .medium, "Lecture 1 notes"),
        Question("At what tilt should I throw a ball so it lands as far away as possible?", .hard, "Lecture 2 notes"),
        Question("equations for motion with constant acceleration", .easy, "Lecture 2 notes"),
        Question("Does a heavy object fall quicker than a light one?", .medium, "Lecture 2 notes"),
        Question("Why is shoving a crate across the floor easiest once it's already going?", .hard, "Lecture 3 notes"),
        Question("When I push on a desk, does it shove my hand in return?", .medium, "Lecture 3 notes"),
        Question("the difference between static and kinetic friction", .easy, "Lecture 3 notes"),
        Question("Is sprinting up a staircase more tiring than strolling?", .medium, "Lecture 4 notes"),
        Question(
            "Does a weightlifter keeping a barbell overhead do anything, mechanically speaking?", .hard,
            "Lecture 4 notes"),
        Question("the formula for kinetic energy", .easy, "Lecture 4 notes"),
        Question("Why do gymnasts bend their legs on touchdown?", .medium, "Lecture 5 notes"),
        Question("Why does a cushioned floor hurt less to fall onto?", .hard, "Lecture 5 notes"),
        Question("elastic and inelastic collisions", .easy, "Lecture 5 notes"),
        Question("What holds the moon on its path instead of letting it wander off?", .hard, "Lecture 6 notes"),
        Question("How long does the space station take to go around the planet?", .easy, "Lecture 6 notes"),
        Question(
            "Does a heavier bob make a clock's tick slower?", .medium, "Lecture 10 notes", "Lab report - pendulum"),
        Question("Why can an opera voice shatter a glass?", .medium, "Lecture 10 notes"),
        Question("What figure did our trial produce for the pull of gravity?", .hard, "Lab report - pendulum"),
        Question("Which homework task involves a toddler leaping onto a carousel?", .hard, "Problem set 5"),
        Question("the ladder leaning on a smooth wall", .easy, "Problem set 5"),
        Question("How do graders reward partial solutions?", .hard, "Exam tips from the tutor"),
        Question("What should I do when I'm stuck during the test?", .medium, "Exam tips from the tutor"),
        Question("When do I go over matrices before the exams?", .hard, "Study plan for January"),
        Question("How much should I sleep before an exam?", .medium, "Study plan for January"),
        Question("Why does a figure skater spin faster with her arms pulled in?", .easy, "Lecture 8 notes"),
        Question("What takes the place of mass for something that turns?", .medium, "Lecture 7 notes"),
        Question("When do I sit the physics test?", .medium, "Pass Physics 1"),
        Question("The yo-yo question I can't solve", .medium, "Problem set 4"),
        Question("Inertia of a ring around its centre", .easy, "Formula sheet.pdf"),
        Question("Why does a longer spanner make a nut easier to turn?", .medium, "Whiteboard - torque.png"),
        // Linear algebra
        Question("Vectors a matrix only stretches", .easy, "Eigenvalues"),
        Question("Does swapping the two factors in a product change the result?", .hard, "Matrix multiplication"),
        Question("which sizes of matrices can be multiplied together", .easy, "Matrix multiplication"),
        Question("How can I tell if a grid of numbers can be undone?", .hard, "Determinants"),
        Question(
            "What does it tell me when a shape's area stays the same after a transformation?", .medium, "Determinants"),
        Question("Three equations, three unknowns, but nothing fits them all: why?", .medium, "Solving linear systems"),
        Question("When do simultaneous conditions contradict each other?", .hard, "Solving linear systems"),
        Question("How do I draw the best trend through scattered data?", .hard, "Orthogonality and projections"),
        Question("When are two vectors at right angles?", .medium, "Orthogonality and projections"),
        Question("Why isn't a flat sheet shifted off the centre a valid subset?", .hard, "Vector spaces"),
        Question("the definition of a basis and dimension", .easy, "Vector spaces"),
        Question("Books still to finish", .hard, "Reading list"),
        // Chemistry
        Question(
            "If I squeeze a sealed container of gases, which way does the balance tip?", .medium, "Chemical equilibrium"
        ),
        Question("Can a helper substance raise my final yield?", .hard, "Chemical equilibrium"),
        Question("Le Chatelier's principle", .easy, "Chemical equilibrium"),
        Question("How does my body keep my blood from turning sour?", .medium, "Acids and bases"),
        Question(
            "Which chemical turns rosy when we drip one liquid into another until neutral?", .hard, "Acids and bases"),
        Question("what pH is pure water", .easy, "Acids and bases"),
        Question("Why does crushed chalk fizz in acid quicker than a lump?", .hard, "Reaction rates"),
        Question("How much quicker does a reaction get when I warm it by ten degrees?", .medium, "Reaction rates"),
        Question(
            "Is it allowed to alter the small digits written under an element symbol?", .medium, "Balancing equations"),
        Question("Rust forming on iron: which kind of reaction is that?", .hard, "Balancing equations"),
        Question("Why does potassium go wilder in water than lithium?", .easy, "Periodic table trends"),
        Question("Why do helium and neon refuse to bond with anything?", .hard, "Periodic table trends"),
        // Biology
        Question("At what strength of brine does a spud neither swell nor shrink?", .hard, "Osmosis lab write-up"),
        Question("Why did the slices put in plain tap water get heavier?", .medium, "Osmosis lab write-up"),
        Question("Which part of a cell is its power station?", .medium, "Cell structure"),
        Question("What do leafy organisms have that animals lack?", .hard, "Cell structure"),
        Question("what mitochondria and ribosomes do", .easy, "Cell structure"),
        Question("Why does a fever that's too high become dangerous for the body's chemistry?", .hard, "Enzymes"),
        Question("Why does pepsin still work in stomach acid?", .easy, "Enzymes"),
        // Ideas
        Question("A cheap way to see the gas giants up close", .hard, "Telescope from a kit"),
        Question("Is a do-it-yourself reflector worth it?", .medium, "Telescope from a kit"),
        Question("build a reflector telescope from a kit", .easy, "Telescope from a kit"),
        Question("Where on the grounds can I revise in silence with my laptop charged?", .hard, "Quiet study spots"),
        Question("a map of quiet places to study on campus", .easy, "Quiet study spots"),
        Question("A tabletop game where spaceships slingshot around worlds", .medium, "Orbit board game"),
        Question("A hobby that quietly explains celestial mechanics", .hard, "Orbit board game"),
        Question("Quizzing myself at growing intervals so things stick", .hard, "Flashcards from my lectures"),
        Question("turn highlighted lecture lines into flashcards", .easy, "Flashcards from my lectures"),
        Question("A video of the lunar cycle built from daily pictures", .hard, "Moon time-lapse"),
        Question("How do I keep my tripod in the same place each time?", .easy, "Moon time-lapse"),
        Question("Somewhere to swap old reading for the semester", .hard, "Textbook lending shelf"),
        Question("a shelf where students swap textbooks", .easy, "Textbook lending shelf"),
        Question("A ghostly correspondence plot at a coastal beacon", .hard, "Story - the lighthouse keeper"),
        Question("the story about letters from a wreck", .easy, "Story - the lighthouse keeper"),
        Question("A tool that tidies away what I throw at it", .hard, "Notes that file themselves"),
        Question("Who explains which topic to the others", .easy, "Study group app"),
        Question("Finding the Pole Star from home", .easy, "Night sky photos"),
        // Red Cross, asked inside it
        Question("the order of the primary survey steps", .easy, "Session 1 - Primary survey", insideSealed: true),
        Question("what to give someone with low blood sugar", .easy, "Diabetic emergency", insideSealed: true),
        Question("steps to roll someone into the recovery position", .easy, "Recovery position", insideSealed: true),
        Question(
            "Where on the torso do the sticky pads of the heart device go?", .medium, "Session 2 - CPR",
            insideSealed: true),
        Question("What to do when a wound won't stop", .medium, "Session 3 - Bleeding and shock", insideSealed: true),
        Question(
            "His mouth suddenly sagged and he couldn't get a sentence out", .medium, "Session 7 - Stroke and seizures",
            insideSealed: true),
        Question("Where do I stab the pen for a bad allergy?", .medium, "Anaphylaxis", insideSealed: true),
        Question(
            "Which word ends my turn when I'm on the walkie-talkie?", .medium, "Radio procedure", insideSealed: true),
        Question(
            "How hard and how quickly do I push on someone's ribcage?", .hard, "Session 2 - CPR", insideSealed: true),
        Question(
            "Someone is grey, clammy and has a racing heartbeat after a fall", .hard, "Session 3 - Bleeding and shock",
            insideSealed: true),
        Question(
            "Someone spilled boiling tea on their arm. What do I do?", .hard, "Session 4 - Burns", insideSealed: true),
        Question(
            "A player twisted an ankle on the pitch, what do I do?", .hard, "Session 5 - Fractures and sprains",
            insideSealed: true),
        Question(
            "Something is stuck in an infant's throat and she can't breathe", .hard, "Session 6 - Choking",
            insideSealed: true),
        Question(
            "A concert guest seems muddled and feels scorching to touch", .hard, "Heat exhaustion and heatstroke",
            insideSealed: true),
        Question(
            "A swimmer pulled from a cold lake is trembling and mumbling", .hard, "Hypothermia", insideSealed: true),
        Question(
            "What do I tell the paramedics when they arrive, and in what sequence?", .hard,
            "Handover to the ambulance crew", insideSealed: true),
        Question("What to pack before going on duty", .hard, "Equipment checklist", insideSealed: true),
        Question("how many back blows for a choking adult", .easy, "Session 6 - Choking", insideSealed: true),
        Question("What went badly at the marathon?", .easy, "Debrief - city marathon", insideSealed: true),
        Question(
            "Lessons from the long-distance race we covered", .hard, "Debrief - city marathon", insideSealed: true),
        Question("how long to cool a burn", .easy, "Session 4 - Burns", insideSealed: true),
        Question("signs of hypothermia", .medium, "Hypothermia", insideSealed: true),
        Question("When is the blood donation day?", .medium, "Shift plan November", insideSealed: true),
    ]

    /// Questions about things neither the library nor the filler notes touch: whatever search shows for them is a
    /// stray.
    public static let unrelatedQuestions = [
        "How do volcanoes erupt?",
        "When did the Roman Empire collapse?",
        "Which chess gambit suits a beginner?",
        "How do glaciers carve valleys?",
        "When were the pyramids of Giza built?",
        "Who designed the dome of Florence cathedral?",
        "Why do whales breach?",
        "Which gods did the Aztecs pray to?",
        "Why did the dinosaurs die out?",
        "What is the tallest peak in Africa?",
        "Who was Merlin in the Arthurian legends?",
        "Who invented movable type in Europe?",
        "What were the causes of the French Revolution?",
        "What is echolocation in bats?",
        "When did the Ming dynasty begin?",
        "Which birds migrate the farthest?",
        "How were medieval castles defended?",
        "How do ants organize their colonies?",
        "Where did the Vikings sail to?",
        "What do caterpillars eat?",
    ]
}
