// The benchmark's notes. Invented, like the demo library: nothing here is the user's.

extension RetrievalBenchmark {
    /// A note written into the benchmark's copy of the demo library: a plain Markdown file without front matter, as
    /// a note from elsewhere is.
    struct Note: Hashable, Sendable {
        /// The name of one of the demo library's spaces.
        var space: String
        /// The folder in the space, empty for its top.
        var folder: String
        var title: String
        var body: String
    }

    /// Notes beside the demo's, so that most questions have answers of their own and every answer has neighbours
    /// that are almost about it: lectures, coursework and ideas in the spaces that mix, first aid in the sealed one.
    static let notes: [Note] = [
        Note(
            space: "Uni", folder: "Physics", title: "Lecture 1 notes",
            body: """
                # Units and measurement

                Every quantity is a number with a unit. The SI base units are the metre, kilogram, second, ampere, kelvin, mole and candela.

                ## Significant figures

                Quote a result to as many significant figures as the least precise input: 3.2 × 4.56 = 15, not 14.592.

                ## Dimensional analysis

                Check an equation by its dimensions before trusting it: both sides must match. Speed is a length over a time. A formula that adds a length to a time is wrong before any numbers go in.

                ## Uncertainty

                An absolute uncertainty is written ± in the same unit. When quantities are multiplied, their percentage uncertainties add.

                #physics
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Lecture 2 notes",
            body: """
                # Kinematics

                Displacement, velocity and acceleration are vectors; distance and speed are their sizes.

                ## Constant acceleration

                - v = u + a t
                - s = u t + ½ a t²
                - v² = u² + 2 a s

                Free fall near the surface: a = g = 9.81 m/s² for every mass, as long as air resistance is small.

                ## Projectiles

                Treat the horizontal and the vertical motion separately: no acceleration sideways, g downwards. The time in the air is set by the vertical part alone. On level ground the range is greatest for a launch angle of 45°.

                - [ ] Redo example 2.7, the stone off the cliff

                #physics
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Lecture 3 notes",
            body: """
                # Newton's laws

                1. A body keeps its velocity unless a net force acts on it (inertia).
                2. F = m a: the net force sets the acceleration.
                3. Forces come in pairs: if A pushes B, B pushes A back, equally hard, in the opposite direction.

                ## Free body diagrams

                Draw the object alone, with every force acting *on* it as an arrow: weight down, the normal force perpendicular to the surface, friction along it, tension along a rope.

                ## Friction

                Static friction holds up to μs N; once sliding, kinetic friction is μk N, usually smaller. That is why it is harder to start pushing a heavy box than to keep it moving.

                #physics
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Lecture 4 notes",
            body: """
                # Work, energy and power

                Work done by a force: W = F d cos θ, in joules. No movement along the force, no work: holding a heavy bag still does none.

                - Kinetic energy: ½ m v²
                - Gravitational potential energy: m g h
                - Energy is conserved: what a falling object loses in height it gains as speed, minus what friction turns into heat.

                Power is work per second, in watts. Climbing the same stairs faster takes more power, not more energy.

                #physics
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Lecture 5 notes",
            body: """
                # Momentum and collisions

                Momentum p = m v is conserved in every collision when no outside force acts.

                - **Elastic:** kinetic energy is conserved too (snooker balls, nearly).
                - **Inelastic:** some kinetic energy goes into heat, sound and bending; the objects may stick together.

                ## Impulse

                Impulse = F Δt = the change in momentum. Stretching the time of an impact lowers the force: a padded mat, a crumple zone, bending your knees when you land.

                #physics
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Lecture 6 notes",
            body: """
                # Circular motion

                Moving in a circle at constant speed is still accelerating: the velocity keeps changing direction. The acceleration points to the centre, a = v² / r.

                The centripetal force is not a new kind of force. It is whatever supplies the pull towards the centre: tension in a string, friction on the tyres, gravity for a satellite.

                ## Orbits

                For a circular orbit, gravity supplies exactly m v² / r. Lower orbits are faster: the space station laps the Earth in about 90 minutes.

                #physics
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Lecture 10 notes",
            body: """
                # Oscillations

                Simple harmonic motion: the restoring force is proportional to the displacement, F = −k x, so the motion is a sine wave in time.

                - Mass on a spring: T = 2π √(m / k)
                - Pendulum, small swings: T = 2π √(L / g). The period depends on the length only, not on the mass, nor on the amplitude while it stays small.

                ## Resonance

                Pushed at its natural frequency, a system's amplitude grows each cycle: a child on a swing, a wine glass and a singer, a bridge in the wind.

                #physics
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Lab report - pendulum",
            body: """
                # Measuring g with a pendulum

                Timed 20 swings for each string length from 0.2 m to 1.0 m and divided by 20, to shrink the error of starting and stopping by hand.

                | Length (m) | Period (s) |
                |---|---|
                | 0.2 | 0.90 |
                | 0.4 | 1.27 |
                | 0.6 | 1.55 |
                | 0.8 | 1.80 |
                | 1.0 | 2.01 |

                Plotting T² against L gives a straight line through the origin with slope 4π²/g, so g = 9.7 ± 0.2 m/s².

                Errors: reaction time on the stopwatch, the string stretching, swings that were too wide. Changing the bob from 50 g to 200 g made no difference within the error.
                """),
        Note(
            space: "Uni", folder: "Physics", title: "Problem set 5",
            body: """
                Due next Friday.

                - [ ] 5.1 A ball rolls down a ramp without slipping: its speed at the bottom (energy, with the rotational part)
                - [ ] 5.2 A ladder leans on a smooth wall: the least angle before it slides
                - [ ] 5.3 A child jumps onto a spinning roundabout: the new angular velocity
                - [ ] 5.4 A satellite moved to a higher orbit: what happens to its period

                Hint from the tutor: 5.3 is conservation of angular momentum, not of energy.
                """),
        Note(
            space: "Uni", folder: "", title: "Exam tips from the tutor",
            body: """
                # Exam tips

                - Read the whole paper first and start with the question you are surest of.
                - Write the unit with every answer; a missing unit loses a mark.
                - Draw a diagram even when the question doesn't ask for one.
                - Show the method: most marks are for the working, not the final number.
                - If stuck, write down what is conserved and what is given, then look for an equation that links them.
                - Leave ten minutes at the end to check signs and powers of ten.
                """),
        Note(
            space: "Uni", folder: "", title: "Study plan for January",
            body: """
                # Revision plan

                Week 1: rotation and angular momentum, problem sets 4 and 5 again.
                Week 2: linear algebra, eigenvalues and determinants, one past paper.
                Week 3: chemistry, equilibrium and rates, flashcards every morning.
                Week 4: two full past papers under timed conditions, then only light review.

                Sleep eight hours the night before; no new topics in the last two days.
                """),
        Note(
            space: "Uni", folder: "Linear Algebra", title: "Matrix multiplication",
            body: """
                # Matrix multiplication

                Entry (i, j) of AB is row i of A times column j of B. An m × n matrix times an n × p one gives an m × p matrix; the inner sizes must agree.

                - In general AB ≠ BA: the order matters.
                - The identity I leaves every matrix as it is.
                - (AB)ᵀ = BᵀAᵀ, with the order reversed.

                #linear-algebra
                """),
        Note(
            space: "Uni", folder: "Linear Algebra", title: "Determinants",
            body: """
                # Determinants

                For a 2 × 2 matrix with rows (a, b) and (c, d) the determinant is ad − bc.

                - det A = 0 exactly when A has no inverse: its columns are linearly dependent and it squashes space flat.
                - |det A| is the factor by which A scales areas (in 2D) or volumes (in 3D); a negative sign means it flips orientation.
                - Swapping two rows changes the sign; adding a multiple of one row to another changes nothing.

                #linear-algebra #exam
                """),
        Note(
            space: "Uni", folder: "Linear Algebra", title: "Solving linear systems",
            body: """
                # Solving linear systems

                Write the equations as an augmented matrix and row reduce it (Gaussian elimination) to echelon form.

                - A pivot in every column of the coefficient part: exactly one solution.
                - A column without a pivot: a free variable, infinitely many solutions.
                - A row that reads 0 = 1: no solution at all, the system is inconsistent.

                - [ ] Practise reduced row echelon form on worksheet B

                #linear-algebra
                """),
        Note(
            space: "Uni", folder: "Linear Algebra", title: "Orthogonality and projections",
            body: """
                # Orthogonality

                Two vectors are orthogonal when their dot product is zero.

                ## Projections

                The projection of b onto the line through a is (a·b / a·a) a: the closest point on that line.

                ## Least squares

                With more equations than unknowns there is usually no exact solution. Least squares finds the x that makes Ax as close to b as possible, from the normal equations AᵀA x = Aᵀb. This is how a straight line is fitted through noisy measurements.

                Gram–Schmidt turns any basis into an orthonormal one.

                #linear-algebra
                """),
        Note(
            space: "Uni", folder: "Linear Algebra", title: "Vector spaces",
            body: """
                # Vector spaces

                A subspace must contain the zero vector and be closed under addition and under multiplying by a scalar.

                - Span: every combination of the given vectors.
                - Linearly independent: none of them is a combination of the others.
                - A basis is an independent set that spans; every basis of a space has the same number of vectors, its dimension.

                Example: the plane x + y + z = 0 is a subspace of R³ with dimension 2; the plane x + y + z = 1 is not, as it misses the origin.
                """),
        Note(
            space: "Uni", folder: "Chemistry", title: "Chemical equilibrium",
            body: """
                # Equilibrium

                At equilibrium the forward and backward reactions run at the same rate, so the amounts stop changing; the reactions themselves don't stop.

                ## Le Chatelier

                A system at equilibrium shifts to undo a change:

                - more reactant: it shifts towards the products
                - higher pressure: it shifts towards the side with fewer gas molecules
                - heating an exothermic reaction: it shifts back towards the reactants

                A catalyst speeds up both directions equally, so it changes how fast equilibrium arrives, not where it lies.

                #chemistry
                """),
        Note(
            space: "Uni", folder: "Chemistry", title: "Acids and bases",
            body: """
                # Acids and bases

                pH = −log[H⁺]: each step down the scale is ten times more acidic. Pure water is 7 at 25 °C.

                - Strong acids (HCl) give up all their protons in water; weak acids (ethanoic acid, in vinegar) only a few.
                - A buffer holds the pH nearly steady when a little acid or base is added: blood is kept at about 7.4 by carbonic acid and hydrogencarbonate.
                - In a titration the indicator changes colour at the end point: phenolphthalein goes from colourless to pink.

                #chemistry
                """),
        Note(
            space: "Uni", folder: "Chemistry", title: "Reaction rates",
            body: """
                # Reaction rates

                Collision theory: particles react only when they collide hard enough (the activation energy) and the right way round.

                Faster when:

                - the concentration is higher (more collisions per second)
                - the temperature is higher (more collisions have enough energy; roughly double for every 10 °C)
                - the solid is powdered (more surface)
                - a catalyst offers a route with a lower activation energy

                #chemistry
                """),
        Note(
            space: "Uni", folder: "Chemistry", title: "Balancing equations",
            body: """
                # Balancing equations

                Atoms are neither made nor destroyed, so each element must appear the same number of times on both sides. Change the coefficients in front, never the subscripts.

                Methane burning: CH4 + 2 O2 → CO2 + 2 H2O

                ## Redox

                Oxidation is loss of electrons, reduction is gain (OIL RIG). The substance that is oxidised is the reducing agent.
                """),
        Note(
            space: "Uni", folder: "Chemistry", title: "Periodic table trends",
            body: """
                # Periodic table

                Across a period (left to right): atoms get smaller, because more protons pull the same shells in tighter; electronegativity and the first ionisation energy rise.

                Down a group: atoms get bigger, with a new shell each row; the outer electrons are easier to remove.

                Group 1 metals react faster going down (lithium fizzes, potassium burns lilac). The noble gases have full outer shells and hardly react at all.

                #chemistry
                """),
        Note(
            space: "Uni", folder: "Biology", title: "Osmosis lab write-up",
            body: """
                # Osmosis practical

                Potato cylinders, 3 cm long, weighed and left in five salt solutions (0 to 0.4 M) for 24 hours, then dried and weighed again.

                | Salt (M) | Mass change |
                |---|---|
                | 0 | +16% |
                | 0.1 | +5% |
                | 0.2 | −3% |
                | 0.3 | −11% |
                | 0.4 | −17% |

                Water moves through the partially permeable membrane towards the more concentrated solution. The line crosses zero at about 0.15 M: the potato's cells are isotonic with that.

                - [ ] Add error bars before handing it in
                """),
        Note(
            space: "Uni", folder: "Biology", title: "Cell structure",
            body: """
                # Cells

                - Nucleus: holds the DNA and controls the cell.
                - Mitochondria: where respiration releases energy, as ATP.
                - Ribosomes: build proteins.
                - Cell membrane: controls what goes in and out.

                Plant cells also have a cellulose cell wall, chloroplasts for photosynthesis and a large permanent vacuole. Bacteria have no nucleus; their DNA floats in a loop.

                #biology
                """),
        Note(
            space: "Uni", folder: "Biology", title: "Enzymes",
            body: """
                # Enzymes

                Enzymes are proteins that speed up reactions without being used up. The substrate fits the active site (lock and key, or induced fit).

                - Too hot, or the wrong pH, and the active site changes shape: the enzyme is denatured, for good.
                - Most human enzymes work best near 37 °C; pepsin in the stomach works best at pH 2.
                - More substrate speeds the reaction up until every active site is busy.

                #biology
                """),
        Note(
            space: "Red Cross", folder: "First aid course", title: "Session 1 - Primary survey",
            body: """
                # Primary survey

                DRABC, in this order:

                - **Danger:** is it safe for me, for bystanders and for the casualty? Never become a second casualty.
                - **Response:** speak loudly, tap the shoulders. AVPU: alert, voice, pain, unresponsive.
                - **Airway:** head tilt, chin lift.
                - **Breathing:** look, listen and feel for up to ten seconds.
                - **Circulation:** look for severe bleeding and treat it first.

                Call for help early, and send a bystander for the defibrillator.
                """),
        Note(
            space: "Red Cross", folder: "First aid course", title: "Session 2 - CPR",
            body: """
                # CPR

                If the casualty is unresponsive and not breathing normally, call 112 and start CPR.

                1. Heel of the hand in the centre of the chest, the other hand on top, arms straight.
                2. 30 compressions, 5 to 6 cm deep, 100 to 120 a minute; let the chest come all the way back up.
                3. Two rescue breaths, then 30 compressions again.

                ## The defibrillator (AED)

                Switch it on and do what it says. One pad below the right collarbone, the other on the left side below the armpit. Nobody touches the casualty while it analyses or shocks. Keep going until the ambulance crew takes over or the person starts to breathe.
                """),
        Note(
            space: "Red Cross", folder: "First aid course", title: "Session 4 - Burns",
            body: """
                # Burns and scalds

                Cool the burn under cool running water for at least 20 minutes, as soon as possible. Take off rings and watches before it swells.

                - Cover loosely with cling film or a clean plastic bag, not fluffy dressings.
                - Don't burst blisters, and never use ice, butter or creams.
                - Chemical burn: brush off any powder first, then flush with plenty of water.
                - Call an ambulance for burns larger than the casualty's hand, on the face or hands, or in a child.
                """),
        Note(
            space: "Red Cross", folder: "First aid course", title: "Session 5 - Fractures and sprains",
            body: """
                # Fractures, sprains and strains

                Signs of a fracture: pain, swelling, deformity, can't move it or bear weight on it. Keep it still in the position you found it in, and support it with padding. An arm goes in a sling.

                Sprains: RICE. Rest, ice wrapped in a cloth (20 minutes at a time), comfortable compression, elevation.

                Open fracture: cover the wound, and don't push the bone back.
                """),
        Note(
            space: "Red Cross", folder: "First aid course", title: "Session 6 - Choking",
            body: """
                # Choking

                Adult, or child over one year:

                1. Encourage them to cough.
                2. Up to five back blows between the shoulder blades, with the heel of the hand.
                3. Up to five abdominal thrusts: stand behind, fist above the navel, pull in and up.
                4. Repeat; call 112 if it doesn't clear. Anyone who had abdominal thrusts sees a doctor afterwards.

                Baby under one: face down along the forearm for back blows, then chest thrusts with two fingers. Never abdominal thrusts.
                """),
        Note(
            space: "Red Cross", folder: "First aid course", title: "Session 7 - Stroke and seizures",
            body: """
                # Stroke

                FAST: **F**ace drooping on one side, **A**rm weakness, **S**peech slurred or strange, **T**ime to call 112. Note the time the symptoms started.

                # Seizures

                - Protect the head with something soft, and move hard objects away.
                - Don't hold them down, and put nothing in their mouth.
                - Time it: call 112 if it lasts more than five minutes or another one follows.
                - Afterwards, the recovery position, and stay until they are fully awake.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Recovery position",
            body: """
                # Recovery position

                For someone breathing but unresponsive:

                1. Kneel beside them, their near arm out at a right angle.
                2. Their far hand against their near cheek.
                3. Bend the far knee up and roll them towards you.
                4. Tilt the head back to keep the airway open.

                Check the breathing every minute until help arrives. If they stop breathing, start CPR.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Anaphylaxis",
            body: """
                # Anaphylaxis

                A severe allergic reaction, within minutes: swelling of the lips and throat, wheezing, hives, feeling faint.

                - Call 112 and say "anaphylaxis".
                - Help them use their own adrenaline auto-injector, into the outer thigh, through clothing if needed.
                - A second dose after 5 minutes if there's no improvement.
                - Sitting up if breathing is hard; lying with legs raised if they feel faint.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Heat exhaustion and heatstroke",
            body: """
                # Heat at summer events

                Heat exhaustion: heavy sweating, headache, cramps, dizziness, pale clammy skin. Move them to shade, lie them down with legs raised, give sips of water or an oral rehydration drink.

                Heatstroke is an emergency: hot, dry, flushed skin, confusion, a temperature over 40 °C. Call 112 and cool them fast: wet towels, fanning, cold packs in the armpits and groin.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Hypothermia",
            body: """
                # Hypothermia

                Shivering, then slurred speech, clumsiness and drowsiness; when the shivering stops it is getting worse.

                - Get them out of the wind and wet, remove wet clothes, wrap them in blankets and a foil blanket, cover the head.
                - Warm sweet drinks if they are fully awake. No alcohol.
                - Warm them slowly. Don't rub their arms and legs or put them in a hot bath.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Diabetic emergency",
            body: """
                # Diabetic emergencies

                Low blood sugar (hypoglycaemia) comes on quickly: shaky, sweaty, pale, confused, sometimes aggressive, as if drunk.

                - If they can swallow: a sugary drink, glucose tablets or sweets, then something starchy.
                - Better within 10 to 15 minutes? Stay with them. Not better: call 112.
                - Unresponsive: recovery position, nothing by mouth, call 112.

                High blood sugar comes on over hours or days, with thirst and a fruity smell on the breath.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Radio procedure",
            body: """
                # Radio

                - Listen first; don't talk over someone.
                - Press, wait a second, then speak: "Control, this is Medic 2, over."
                - Keep it short: give your location first, then the casualty.
                - Numbers and names in the phonetic alphabet: Alpha, Bravo, Charlie, Delta.
                - "Over" means I'm waiting for your reply, "out" means the conversation is finished. Never both together.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Handover to the ambulance crew",
            body: """
                # Handover

                Use ATMIST, short and in this order: Age, Time of incident, Mechanism, Injuries found, Signs (pulse, breathing, response), Treatment given.

                Then a SAMPLE history if there is time: symptoms, allergies, medications, past illnesses, last meal, events leading up.

                Hand over the written casualty card too, and say what you've seen change.
                """),
        Note(
            space: "Red Cross", folder: "", title: "Debrief - city marathon",
            body: """
                # Debrief: city marathon

                What went well: the two first aid posts, at 10 km and at the finish, were enough; every runner we treated left on their own feet.

                What went badly:

                - Radios had no signal under the railway bridge; we used phones there.
                - We ran out of foil blankets at the finish within an hour.
                - Most cases were blisters, cramps and runners who hadn't drunk enough.

                Next time: twice the foil blankets, a runner on a bike between posts, and a meeting point marked on the map.
                """),
        Note(
            space: "Ideas", folder: "", title: "Telescope from a kit",
            body: """
                # Build a telescope

                A 130 mm reflector from a kit costs about half of a ready-made one. The mirror and the eyepieces come finished; I would build the tube and the wooden mount.

                - Saturn's rings and Jupiter's moons should be visible.
                - Collimating the mirror takes practice.
                - [ ] Ask the astronomy society whether they lend tools

                #idea
                """),
        Note(
            space: "Ideas", folder: "", title: "Quiet study spots",
            body: """
                # Quiet study spots

                A map of the campus: where it is really silent, where there are power sockets, and how full each room is at different times of day. Students add spots and rate them.

                - Start with the library's top floor and the empty seminar rooms after 4 pm.
                - [ ] Sketch the first version on paper

                Related: [[Study group app]]. #idea
                """),
        Note(
            space: "Ideas", folder: "", title: "Orbit board game",
            body: """
                # Orbit board game

                Players fly probes between planets and save fuel by swinging past them (a gravity assist), like Voyager did. The board is a spiral of orbits; cards change a planet's position every round.

                - Short games, 30 minutes
                - Could teach Kepler's laws without saying so

                #idea
                """),
        Note(
            space: "Ideas", folder: "", title: "Flashcards from my lectures",
            body: """
                # Flashcards from my lectures

                Highlight a line in a lecture note and it becomes a flashcard. The app asks me again after one day, then three, then a week, longer each time I get it right (spaced repetition).

                - Works offline
                - Mark a card as "never ask again"

                Related: [[Study plan for January]]. #idea
                """),
        Note(
            space: "Ideas", folder: "", title: "Moon time-lapse",
            body: """
                # Moon time-lapse

                One photo of the moon every clear evening for a month, from the same spot on the balcony with the same zoom, then stitch them into a short film of the phases.

                - The tripod's spot stays marked with tape
                - An exposure short enough to keep the craters sharp

                Related: [[Night sky photos]]. #photography
                """),
        Note(
            space: "Ideas", folder: "", title: "Textbook lending shelf",
            body: """
                # Textbook lending shelf

                A shelf in the common room where students leave textbooks they no longer need and borrow others for a term. A notebook on the shelf says who has what.

                - Ask the student union for space
                - Start with my own first-year books

                #idea
                """),
        Note(
            space: "Ideas", folder: "", title: "Story - the lighthouse keeper",
            body: """
                # Story idea: the lighthouse keeper

                A keeper on a rock far out at sea starts getting letters from a ship that sank forty years ago. Each letter answers something he wrote in his log the night before.

                - Who is writing them?
                - The end: he finds his own handwriting

                #idea #writing
                """),
    ]
}
