"""Visualizations (kind "visualization") and the practices the check-in recommends."""
from library import practice, seg, add, SITUATIONS  # noqa: F401

# Every success visualization here follows the research: not only the shiny outcome, but the
# steps (process simulation), the obstacle (mental contrasting) and an if-then plan.

# ---------------------------------------------------------------- Visualize
add(practice("best-possible-self", "Best Possible Self", "10 min · a good year, and the way there", "visualization",
             "Picture yourself a year from now, after things went as well as they realistically could – then trace the path back to today and pick one step for this week. "
             "Imagining a best possible self raised optimism and mood in studies (King 2001; Peters et al. 2010).",
             soundscape="drone", tags="future;optimism;goals;visualization", collection="Visualize",
             symbol="sun.max", color="dawn"),
    [
        seg("Arrive", "speak", 45,
            "Sit comfortably and let your eyes close, or rest them on one point in front of you. [pause 3s] A slower breath in… and a long breath out. [pause 4s] "
            "You're going to imagine a good future. A realistic one. And then the road that leads there.",
            "Eyes closed or resting on one point"),
        seg("One year from now", "speak", 75,
            "Picture yourself one year from today. Things have gone as well as they realistically could. [pause 2s] Not a miracle. Just you, at your best, with a year of good effort behind you. [pause 5s] "
            "Where are you? What time of day is it? What can you see around you?",
            "A year from now · as well as it could realistically go"),
        seg("Work", "speak", 75,
            "Start with your work, or whatever fills your days. [pause 2s] What has gone well this year? What are you doing that you're glad about? [pause 10s] "
            "Notice how it feels to be that person.",
            "Work · what went well, what you're glad about"),
        seg("Health", "speak", 70,
            "Now your body and your health. [pause 2s] How do you sleep… how do you move… how do you eat? [pause 4s] How do you feel when you wake up in the morning?",
            "Health · sleep, movement, energy"),
        seg("People", "speak", 80,
            "Now the people in your life. [pause 2s] Who is close to you a year from now? How do you treat them… and how do they treat you? [pause 10s] "
            "Let one scene appear. A meal, a walk, a conversation.",
            "Relationships · let one scene appear"),
        seg("Take it in", "rest", 45,
            "Stay with this picture of your best possible self. Let it be detailed. Let it be warm.",
            "Stay with the picture"),
        seg("The way there", "speak", 100,
            "Now walk back from there to today, slowly. [pause 3s] What did you do along the way? Which habits did you build? Which hard conversations did you have? Where did you keep going when it was dull? [pause 12s] "
            "And what got in the way… and how did you handle it?",
            "Walk back to today · the steps · what got in the way"),
        seg("One step this week", "speak", 70,
            "From all those steps, choose one you can take this week. Small and concrete. [pause 6s] When will you do it? Where? [pause 8s] "
            "Say it to yourself in one sentence.",
            "One small step this week · when and where"),
        seg("Return", "speak", 40,
            "Take a deeper breath. [pause 3s] Feel your feet, your seat, the room around you. [pause 3s] When you're ready, open your eyes. If you like, write the step down.",
            "Open your eyes · write the step down"),
    ],
    notes=[
        ("Why it works", "Writing or imagining your best possible self for a few minutes raises optimism and mood (King 2001; Peters et al. 2010). Keep it realistic – “as well as it could reasonably go” – so it feels reachable."),
        ("A dream is not a plan", "Daydreams of a perfect outcome can feel so good that they drain the energy to act (Kappes & Oettingen 2011). That's why this practice ends with the way there, the obstacles and one step for this week."),
    ])

add(practice("woop", "WOOP · Wish, Outcome, Obstacle, Plan", "8 min · from wish to if-then plan", "visualization",
             "Name a wish, picture the best outcome, then face the inner obstacle and make an if-then plan for it. "
             "Pairing the dream with its obstacle and a plan helps people follow through more than positive thinking alone (Oettingen 2014; Gollwitzer & Sheeran 2006).",
             soundscape="drone", tags="goals;habits;planning;visualization", collection="Visualize",
             symbol="target", color="sand"),
    [
        seg("Arrive", "speak", 40,
            "Settle in and let your eyes close. [pause 2s] Three slow breaths. [pause 12s] WOOP stands for wish, outcome, obstacle, plan. We'll take them one at a time.",
            "Wish · Outcome · Obstacle · Plan"),
        seg("Wish", "speak", 60,
            "Wish. Think of something you want for the next few weeks. Important to you, a little challenging, but possible. [pause 6s] "
            "Sum it up in three to six words.",
            "W · a wish for the next weeks, in 3–6 words"),
        seg("Outcome", "speak", 100,
            "Outcome. Imagine the best thing about fulfilling this wish. How would it feel? What would change? [pause 5s] "
            "Picture it as vividly as you can. Let yourself enjoy it.",
            "O · the best outcome, as vividly as you can"),
        seg("Obstacle", "speak", 110,
            "Obstacle. Now ask: what is it in me that holds me back? Not the boss, not the weather. Something inside you. A habit, a feeling, an excuse, a belief. [pause 6s] "
            "Find the main one. [pause 6s] Imagine the moment it shows up. Where are you? What does it feel like?",
            "O · the main inner obstacle · picture the moment"),
        seg("Plan", "speak", 80,
            "Plan. What can you do when that obstacle shows up? One action, or one thought. [pause 6s] "
            "Put it into one sentence. If this obstacle shows up… then I will… and finish it with your action.",
            "P · If [obstacle], then I will [action]."),
        seg("Three times", "speak", 60,
            "Now say your plan silently, three times. [pause 2s] Once. [pause 8s] Twice. [pause 8s] And a third time.",
            "Say it silently, three times"),
        seg("Close", "speak", 30,
            "Picture the obstacle showing up… and you, doing your plan. [pause 6s] Open your eyes when you're ready.",
            "Obstacle shows up → you do your plan"),
    ],
    cues=[(160, "Stay with it. What do you see… what do you feel?")],
    notes=[
        ("Why the obstacle matters", "Imagining only the happy ending can feel like you've already arrived and saps the energy to act (Oettingen & Mayer 2002; Kappes & Oettingen 2011). Contrasting the wish with what stands in its way – mental contrasting – links the two and gets you moving."),
        ("If-then plans", "“If X happens, then I will do Y” hands the decision to the situation, so you don't have to find willpower in the moment. Across many studies, such implementation intentions had a medium-to-large effect on reaching goals (Gollwitzer & Sheeran 2006)."),
        ("Choose a reachable wish", "Mental contrasting builds commitment when success feels likely – and helps you let go when it doesn't (Oettingen, Pak & Schnetter 2001). So pick a wish that is challenging but within reach."),
    ])

add(practice("process-rehearsal", "See the Steps", "7 min · rehearse tomorrow's key task", "visualization",
             "Walk through your most important task step by step, including the moment it gets hard and how you keep going. "
             "Picturing the steps works better than picturing the result (Pham & Taylor 1999).",
             soundscape="drone", tags="work;focus;planning;visualization", collection="Visualize;Focus",
             symbol="list.number", color="sage"),
    [
        seg("Arrive", "speak", 35,
            "Sit comfortably and close your eyes. [pause 2s] A slow breath in… and a long breath out. [pause 4s] Bring to mind the one task that matters most tomorrow, or later today.",
            "The one task that matters most"),
        seg("Set the scene", "speak", 60,
            "See where you'll be when you start it. The room, the desk, the light. [pause 5s] What time is it? What did you just do before? [pause 8s] "
            "See yourself sitting down to begin.",
            "Where · when · what came just before"),
        seg("First move", "speak", 60,
            "Now the very first action. Not the whole task, just the first move. Opening the file. Picking up the phone. Writing the first line. [pause 4s] "
            "See your hands doing it, at real speed.",
            "Only the first move · at real speed"),
        seg("Step by step", "speak", 75,
            "Keep going, step by step. What comes next? And after that? [pause 10s] Let it unfold at its real pace. No need to skip ahead.",
            "What comes next · and after that"),
        seg("When it gets hard", "speak", 90,
            "Now the moment it gets hard. You get stuck, bored, or unsure. Maybe you reach for your phone. [pause 5s] Notice how that feels in your body. [pause 5s] "
            "Now see yourself staying. One breath… and the next small step.",
            "Stuck, bored, unsure → one breath, next small step"),
        seg("End of the block", "speak", 60,
            "See yourself reaching the end of this work block. What's done? What's left? [pause 6s] Notice what it feels like to have kept going.",
            "What's done · what it feels like to have kept going"),
        seg("If-then", "speak", 40,
            "Make one plan. If I get stuck, then I will… [pause 10s] Say it once more. [pause 8s] Open your eyes when you're ready.",
            "If I get stuck, then I will …"),
    ],
    notes=[
        ("Process beats outcome", "Students who spent a few minutes a day picturing how they would study – where, when, what – studied more and got better grades than students who pictured getting a top grade (Pham & Taylor 1999; Taylor et al. 1998)."),
        ("Rehearse the hard part", "Seeing the difficult moment and your response in advance makes the response easier to find when it happens. That's the idea behind if-then plans (Gollwitzer 1999)."),
    ])

add(practice("performance-rehearsal", "Peak Performance Rehearsal", "6 min · before a match, pitch or exam", "visualization",
             "Run the event in your head as if it's happening – first person, real tempo, all senses – including a mistake and how you reset. "
             "Mental practice improves performance, most when it is close to the real thing (Driskell et al. 1994; Holmes & Collins 2001).",
             soundscape="drone", tags="performance;sport;exam;pressure;visualization", collection="Visualize",
             symbol="flag.checkered", color="ember"),
    [
        seg("Take position", "speak", 35,
            "If you can, take the position you'll be in. Standing, seated at a desk, holding your racket or your notes. [pause 3s] Eyes closed or soft. [pause 2s] One slow breath.",
            "Take the real posture · hold what you'll hold"),
        seg("Your reset", "speak", 40,
            "First, set up your reset: one breath, one cue word, next point. [pause 2s] Choose a short cue word. Steady… now… next… or your own.",
            "Reset = one breath · one cue word · next point"),
        seg("The place", "speak", 45,
            "See the place where it will happen, through your own eyes. [pause 3s] The light. The sounds. The temperature. Who is there. [pause 8s] Feel your feet on the ground there.",
            "Through your own eyes · light, sounds, people"),
        seg("Before the start", "speak", 40,
            "It's a minute before you begin. Notice the nerves. A faster heart, maybe tight hands. [pause 4s] That's energy. It means this matters.",
            "Nerves are energy"),
        seg("Begin", "speak", 80,
            "Now begin. At real speed, not slow motion. [pause 2s] The first point, the first sentence, the first question. [pause 4s] "
            "See it, hear it, feel your body doing it well.",
            "Real speed · see it, hear it, feel it"),
        seg("A mistake", "speak", 55,
            "Something goes wrong. A missed shot, a lost word, a blank. [pause 4s] Notice the jolt. [pause 3s] Now your reset. One breath… your cue word… next point.",
            "Mistake → one breath · cue word · next point"),
        seg("Back in rhythm", "speak", 40,
            "See yourself back in rhythm. The next part goes well. [pause 3s] Keep going to the end, at real tempo.",
            "Back in rhythm · to the end"),
        seg("Finish", "speak", 25,
            "The end. Notice what you did well, and how you came back after the mistake. [pause 5s] Open your eyes. You're ready.",
            "You're ready", style="motivational"),
    ],
    notes=[
        ("PETTLEP", "Sport psychologists use the PETTLEP checklist for imagery that carries over: Physical (your real posture), Environment, Task, Timing (real tempo), Learning (update it as you improve), Emotion (include the nerves) and Perspective (through your own eyes) (Holmes & Collins 2001)."),
        ("Rehearse the reset", "Picturing only a perfect run leaves you unprepared. Rehearsing a mistake and a quick reset – one breath, one cue word, next point – gives you something practised to fall back on."),
        ("Does it work?", "A meta-analysis found that mental practice reliably improves performance – a little less than physical practice, and best used alongside it (Driskell, Copper & Moran 1994)."),
    ])

add(practice("future-self", "Meet Your Future Self", "10 min · a visit five years ahead", "visualization",
             "Walk through a door and meet yourself five years from now: how they live, one question, one sentence of advice. "
             "Feeling close to your future self goes along with more far-sighted choices (Hershfield 2011).",
             soundscape="wind", tags="future;values;decisions;visualization", collection="Visualize",
             symbol="person.2", color="lavender"),
    [
        seg("Arrive", "speak", 40,
            "Sit or lie comfortably and close your eyes. [pause 3s] Let the breath slow down by itself. [pause 6s] Feel the weight of your body, supported.",
            "Let the breath slow down"),
        seg("The path", "speak", 75,
            "Imagine you're walking along a quiet path. Notice what's under your feet. [pause 5s] The air… the light… the sounds around you. [pause 8s] "
            "Up ahead there's a door. Walk toward it, at an easy pace.",
            "A quiet path · a door ahead"),
        seg("The door", "speak", 50,
            "You reach the door. Behind it lives the person you're becoming, five years from now. [pause 4s] Feel the handle under your hand. [pause 3s] Open it, and step through.",
            "Five years from now · step through"),
        seg("Their home", "speak", 80,
            "Look around. This is where your future self lives. [pause 4s] What do you see? What does it smell like? Is it quiet, or full of life? [pause 12s] "
            "Notice the small things. What's on the table. What's on the walls.",
            "Where they live · the small details"),
        seg("Meeting", "speak", 80,
            "Now your future self comes toward you. Five years older. [pause 4s] How do they move? How do they look at you? [pause 8s] "
            "Notice their face, their voice, the way they greet you.",
            "Face · voice · how they greet you"),
        seg("An ordinary day", "speak", 60,
            "Ask them to show you an ordinary day. What do they spend their time on? Who is around them?",
            "An ordinary day in their life"),
        seg("One question", "speak", 90,
            "Ask them one question. The one that matters most to you right now. [pause 6s] Wait for the answer. It may be words, an image, or just a feeling.",
            "Ask one question · wait for the answer"),
        seg("Advice", "speak", 50,
            "Before you go, they give you one sentence of advice. Listen.",
            "One sentence of advice"),
        seg("Thank them", "speak", 40,
            "Thank them. A nod, a hug, a handshake. [pause 6s] Then turn, and walk back through the door.",
            "Thank them · walk back through the door"),
        seg("Return", "speak", 35,
            "Back on the path… and back in this room. [pause 3s] Feel your body, your breath. [pause 4s] Remember the sentence. "
            "When you're ready, open your eyes. You might write it down.",
            "Remember the sentence · write it down"),
    ],
    notes=[
        ("Why meet your future self", "Many people think of their future self almost like a stranger – and treat them that way. Feeling closer to that person goes along with more saving and more long-term choices, and in experiments, seeing an age-progressed picture of themselves made people put more money toward retirement (Hershfield 2011; Hershfield et al. 2011)."),
        ("Keep it human", "Your future self isn't perfect – just someone who kept going. If no clear image comes, a feeling or a sense of their presence is enough."),
    ])

add(practice("mountain-meditation", "Mountain Meditation", "10 min · steady through all weather", "visualization",
             "Sit like a mountain while light, weather and seasons pass over you. "
             "A classic image from Jon Kabat-Zinn's mindfulness teaching: moods move like weather, and you can stay steady underneath.",
             style="meditative", soundscape="wind", tags="steadiness;equanimity;mindfulness;visualization", collection="Visualize",
             symbol="mountain.2", color="stillwater"),
    [
        seg("Sit like a mountain", "speak", 60,
            "Sit upright, with a sense of dignity. Feet grounded, spine tall, shoulders soft. [pause 4s] Hands resting. Eyes closed. [pause 4s] Let the breath move on its own.",
            "Upright · grounded · dignified"),
        seg("See the mountain", "speak", 90,
            "Picture a mountain. One you know, or one you imagine. [pause 4s] See its peak… its slopes… its wide base, rooted deep in the earth. [pause 6s] "
            "Maybe snow at the top. Forests lower down. Streams.",
            "Peak · slopes · a wide, rooted base"),
        seg("Become the mountain", "speak", 90,
            "Now bring the mountain into your body. Your head is the peak. Your shoulders and arms are the slopes. Your seat and legs are the base, rooted in the ground. [pause 6s] "
            "Sit as the mountain sits. Still. Simply here.",
            "Head the peak · shoulders the slopes · seat the base"),
        seg("Day and night", "speak", 75,
            "The sun moves across the sky. Light and shadow shift on the slopes, moment by moment. [pause 6s] Night falls. Darkness, stars, the moon. [pause 6s] "
            "Then dawn again. And the mountain just sits.",
            "Light and shadow · night · dawn"),
        seg("Weather", "speak", 90,
            "Weather comes. Clouds, rain, storms. Fog so thick you can't see the mountain at all. [pause 6s] Wind pulls at the trees. [pause 4s] And the mountain stays.",
            "Storms and fog · the mountain stays"),
        seg("Seasons", "speak", 90,
            "Seasons pass. Snow in winter. Green in spring. Summer heat. The colours of autumn. [pause 6s] "
            "People come and go. Some admire it, some don't notice it. [pause 4s] The mountain stays itself.",
            "Winter · spring · summer · autumn"),
        seg("Your weather", "speak", 75,
            "Your thoughts and feelings are weather, too. Moods, worries, joys. [pause 4s] They're real. They pass across you. [pause 4s] "
            "And underneath, you can stay, like the mountain.",
            "Moods are weather · you can stay"),
        seg("Return", "speak", 30,
            "Let the image go. Feel your body sitting here. [pause 4s] Take the mountain with you. Open your eyes.",
            "Take the mountain with you"),
    ],
    notes=[
        ("Where it comes from", "The mountain meditation is a classic of Jon Kabat-Zinn's mindfulness teaching (Kabat-Zinn 1994, Wherever You Go, There You Are). It turns equanimity into a picture you can remember."),
        ("Weather, not climate", "Moods are like weather: real, sometimes fierce, always passing. The point isn't to feel nothing – it's to stay put while things move."),
    ])

add(practice("safe-place", "Your Calm Place", "6 min · build a place to come back to", "visualization",
             "Build a place where you feel safe and at ease, sense by sense, and give it a cue word so you can return in a few breaths. "
             "Therapists use the same exercise to give people a reliable way to settle (Shapiro 2001).",
             soundscape="ocean", tags="calm;safety;anxiety;visualization", collection="Visualize",
             symbol="house", color="ocean"),
    [
        seg("Arrive", "speak", 30,
            "Get comfortable and close your eyes. [pause 2s] Breathe in… and let a long breath out. [pause 5s] And once more.",
            "Long breath out"),
        seg("Choose a place", "speak", 45,
            "Bring to mind a place where you feel safe and calm. Real or imagined. A beach, a room, a forest, a kitchen from long ago. [pause 8s] "
            "If several come, choose one.",
            "Real or imagined · choose one"),
        seg("See", "speak", 40,
            "Look around. What do you see? Colours, light, shapes. Near… and far.",
            "See · colours, light, shapes"),
        seg("Hear", "speak", 35,
            "What do you hear? Or is it quiet?",
            "Hear"),
        seg("Feel", "speak", 40,
            "What do you feel? The ground under you. The air on your skin. The temperature.",
            "Feel · ground, air, warmth"),
        seg("Smell and taste", "speak", 30,
            "Is there a smell here? A taste in the air?",
            "Smell · taste"),
        seg("Calm in the body", "speak", 60,
            "Notice the calm in your body as you rest here. Where do you feel it most? [pause 8s] Let it spread a little.",
            "Where do you feel the calm?"),
        seg("A cue word", "speak", 50,
            "Now give this place a word. One word that brings you back here. [pause 8s] Say it silently, while you feel the calm. [pause 8s] Once more.",
            "One word for this place"),
        seg("Return", "speak", 30,
            "This place is yours. You can come back with your word and a few slow breaths. [pause 4s] Slowly come back to the room. Open your eyes.",
            "Your word + a few slow breaths = back here"),
    ],
    notes=[
        ("Where it comes from", "Therapists use a “calm place” or “safe place” exercise to give people a reliable way to settle before and after difficult work, for example in EMDR therapy (Shapiro 2001)."),
        ("If it turns uncomfortable", "If an unpleasant memory or feeling shows up, open your eyes, feel your feet, and choose a different place – an imagined one works just as well."),
        ("Use the word", "Practise it a few times when you're already calm. Later, when you're tense, say the word and take three slow breaths – the place comes back faster each time."),
    ])

add(practice("confidence-anchor", "Remember a Win", "5 min · relive a success, keep the feeling", "visualization",
             "Relive a moment when you did something hard and did it well, feel it in your body, and link it to a small gesture. "
             "Your own past successes are the strongest source of confidence (Bandura 1997).",
             soundscape="drone", tags="confidence;courage;self-efficacy;visualization", collection="Visualize",
             symbol="trophy", color="dawn"),
    [
        seg("Arrive", "speak", 25,
            "Sit tall and let your eyes close. [pause 2s] One slower breath.",
            "Sit tall · one slow breath"),
        seg("Choose a win", "speak", 45,
            "Remember a time you did something hard, and did it well. Big or small. A talk you gave, a problem you solved, a day you kept going. [pause 10s] Choose one.",
            "Something hard you did well"),
        seg("Be there again", "speak", 60,
            "Go back there. See it through your own eyes. [pause 3s] Where are you? Who is there? What can you hear?",
            "Through your own eyes · where, who, what you hear"),
        seg("What you did", "speak", 50,
            "Notice what you actually did. The effort. The choices. The moment you kept going.",
            "Your effort · your choices"),
        seg("The feeling", "speak", 50,
            "Now feel it. Where is it in your body? Maybe the chest, the shoulders, the way you sit. [pause 6s] Let it grow a little.",
            "Where is the feeling? · let it grow"),
        seg("Anchor it", "speak", 45,
            "At the peak of the feeling, press your thumb and index finger together. [pause 3s] Hold… and feel. [pause 8s] Let go. [pause 3s] "
            "Once more. Thumb and finger… feel it… [pause 8s] and release.",
            "Press thumb and index finger · feel · release"),
        seg("Return", "speak", 25,
            "Take a breath. Open your eyes. [pause 2s] Next time you need it, press thumb and finger, and remember.",
            "Thumb and finger = remember"),
    ],
    notes=[
        ("Why remember a win", "Albert Bandura found that our own past successes – mastery experiences – are the strongest source of the belief that we can do something (Bandura 1977; Bandura 1997). Reliving one in detail brings that evidence back to mind."),
        ("The gesture", "The thumb-and-finger press has no power of its own. It's a reminder: practised a few times together with the feeling, it becomes a quick way to call up the memory before a hard moment."),
    ])

add(practice("tomorrow-rehearsal", "Tomorrow, Done Well", "6 min · evening review and plan", "visualization",
             "Close today with one thing that went well, then walk through tomorrow morning and your first work block, with one if-then plan. "
             "A concrete plan lets the mind put unfinished tasks down for the night (Masicampo & Baumeister 2011).",
             soundscape="night", tags="evening;planning;sleep;visualization", collection="Visualize;Evenings & Sleep",
             symbol="moon.stars", color="night"),
    [
        seg("Settle", "speak", 30,
            "Let the day settle. Lean back and let your eyes close. [pause 3s] A long breath out.",
            "Lean back · long breath out"),
        seg("One good thing", "speak", 60,
            "Look back at today. Find one thing that went well. Small is fine. [pause 8s] Why did it go well? What part of it was yours?",
            "One thing that went well · why"),
        seg("Set it down", "speak", 30,
            "Whatever is unfinished… it has a place tomorrow. You can set it down for tonight.",
            "Unfinished things wait for tomorrow"),
        seg("Tomorrow morning", "speak", 75,
            "Now picture tomorrow morning. You wake up. What's the first thing you do? [pause 6s] See yourself getting up. The light in the room. The first drink. [pause 8s] "
            "Move through the morning the way you'd like it, at a calm pace.",
            "Tomorrow morning, the way you'd like it"),
        seg("First work block", "speak", 75,
            "Now the first block of work. Where do you sit down? What do you start with? [pause 6s] See the first action. Your hands on it. [pause 8s] "
            "See yourself staying with it.",
            "First work block · first action"),
        seg("If-then", "speak", 55,
            "What might pull you off track? The phone, a message, a mood. [pause 6s] Make one plan. If that happens… then I will… [pause 10s] Say it once more.",
            "If [distraction], then I will …"),
        seg("Rest", "speak", 35,
            "That's tomorrow, done well in advance. [pause 3s] Let it go now. The plan will be there in the morning. [pause 4s] Rest.",
            "The plan will be there in the morning"),
    ],
    notes=[
        ("Plans quiet the mind", "Unfinished tasks keep tugging at attention. Making a specific plan for them reduced those intrusive thoughts in experiments (Masicampo & Baumeister 2011). Five minutes of writing tomorrow's to-do list at bedtime even helped people fall asleep faster (Scullin et al. 2018) – so jot the plan down if you like."),
        ("One good thing", "Noticing what went well and why is a short form of the “three good things” exercise, which raised well-being in a randomized trial (Seligman et al. 2005)."),
    ])

# ---------------------------------------------------------------- Check-in recommendations
add(practice("cyclic-sighing", "Cyclic Sighing · 5 min", "5 min · double inhale, long exhale", "breathing",
             "Five minutes of sighing breaths: a double inhale through the nose, a long exhale through the mouth. "
             "Done daily, it lifted mood more than the same time of mindfulness meditation (Balban et al. 2023).",
             style="calm", soundscape="ocean", tags="stress;mood;calm;daily", collection="Breathwork;Quick Resets",
             symbol="wind", color="ocean"),
    [
        seg("How it works", "speak", 18,
            "Inhale through the nose… then a second short sip to fill the lungs. [pause 1s] Then breathe out slowly through the mouth, all the way.",
            "Double inhale through the nose · long exhale through the mouth"),
        seg("Cyclic sighing", "breathe", 270, "",
            "In · sip · long, slow out", breath="2+1-0-6"),
        seg("Done", "rest", 12,
            "Let the breath return to its own rhythm. [pause 2s] Notice how you feel.",
            "Notice how you feel"),
    ],
    cues=[(150, "Keep the exhale long and easy."),
          (260, "Last few breaths.")],
    notes=[
        ("The study", "In a month-long trial, five minutes a day of cyclic sighing improved mood more than five minutes of mindfulness meditation, and went along with a lower breathing rate at rest (Balban et al. 2023, Cell Reports Medicine)."),
        ("How to do it", "Inhale through the nose, then take a second short sip to fill the lungs completely. Exhale slowly through the mouth until empty. If six seconds feels long, just make the exhale clearly longer than the inhale. Stop if you get dizzy."),
    ])

add(practice("nsdr-10", "NSDR · 10-Minute Deep Rest", "10 min · lying down, then wake up gently", "body_scan",
             "Non-sleep deep rest: lie down, lengthen the exhale, move attention through the body and rest deeply – then wake up gently. "
             "Ten minutes of deep rest can restore energy without the grogginess of a long nap.",
             style="sleepy", soundscape="brown_noise", tags="rest;nap;energy;midday;nsdr", collection="Quick Resets",
             symbol="zzz", color="mist"),
    [
        seg("Lie down", "speak", 50,
            "Lie down on your back, arms by your sides. [pause 3s] Let your eyes close. [pause 3s] For the next ten minutes there is nothing to do. "
            "Rest without sleeping. Stay just awake enough to hear the voice.",
            "On your back · nothing to do · rest without sleeping"),
        seg("Long exhales", "speak", 55,
            "Breathe in through the nose… and let a long, slow breath out. [pause 5s] Again. In… and a long breath out. [pause 6s] Let every exhale be longer than the inhale.",
            "Long, slow exhales"),
        seg("Right side", "speak", 75,
            "Bring your attention to the right hand. [pause 2s] The thumb… the fingers… the palm. [pause 3s] The wrist… the forearm… the elbow. [pause 2s] "
            "The upper arm… the shoulder. [pause 2s] The right side of the chest. The right hip. [pause 2s] The thigh… the knee… the calf. [pause 2s] The right foot.",
            "Right hand, arm, side, leg, foot"),
        seg("Left side", "speak", 75,
            "Now the left hand. [pause 2s] The thumb… the fingers… the palm. [pause 3s] The wrist… the forearm… the elbow. [pause 2s] "
            "The upper arm… the shoulder. [pause 2s] The left side of the chest. The left hip. [pause 2s] The thigh… the knee… the calf. [pause 2s] The left foot.",
            "Left hand, arm, side, leg, foot"),
        seg("Back and face", "speak", 60,
            "The back of the head. The spine. [pause 2s] The shoulder blades… the lower back. [pause 3s] The belly… the chest… the throat. [pause 3s] "
            "The jaw, loose. The eyes, heavy. The forehead, smooth.",
            "Back · belly · chest · face"),
        seg("Whole body", "speak", 70,
            "Now feel the whole body at once. [pause 4s] Heavy… warm… resting on the ground. [pause 6s] Let the breath happen on its own. [pause 6s] If thoughts come, let them drift.",
            "The whole body at once · heavy, warm"),
        seg("Deep rest", "rest", 130,
            "Just rest.",
            "Deep rest"),
        seg("Waking", "speak", 65,
            "Slowly begin to come back. [pause 3s] Take a deeper breath. [pause 4s] Move your fingers and toes. [pause 4s] Stretch, the way your body wants to. [pause 6s] "
            "Roll onto your side, and rest there for a moment.",
            "Deeper breath · fingers and toes · stretch · roll to the side", style="calm"),
        seg("Up", "speak", 20,
            "When you're ready, sit up slowly and open your eyes. [pause 3s] Take your time before you stand. Welcome back.",
            "Sit up slowly · welcome back", style="calm"),
    ],
    notes=[
        ("What NSDR is", "Non-sleep deep rest is a plain-language name for practices like yoga nidra: lying still, slow breathing and a guided tour through the body. In a brain-imaging study of experienced practitioners, yoga nidra came with increased dopamine release (Kjaer et al. 2002)."),
        ("A midday slot", "Ten minutes fits a lunch break. In a sleep-lab study, a ten-minute afternoon nap restored alertness right away, while longer naps brought a spell of grogginess first (Brooks & Lack 2006). If you fall asleep here, that's fine – your body needed it."),
    ])

add(practice("focus-primer", "Focus Primer", "3 min · before deep work", "focus",
             "Clear the desk, sit up, count ten breaths, name the one task and its first action – then open it. "
             "Even a single short meditation improved attention in beginners (Norris et al. 2018).",
             soundscape="brown_noise", tags="focus;work;deep-work;quick", collection="Focus;Quick Resets",
             symbol="scope", color="sage"),
    [
        seg("Clear", "activity", 25,
            "Close everything you won't need for this block. Phone out of sight.",
            "Close other tabs · phone out of sight · notifications off"),
        seg("Posture", "speak", 15,
            "Sit tall. Feet on the floor. Let your eyes close, or rest them on the desk.",
            "Sit tall · feet on the floor"),
        seg("Ten breaths", "rest", 80,
            "Now count ten breaths. In… out… one. In… out… two. Up to ten. If you lose count, start again at one.",
            "Count ten breaths · lost count? start at one"),
        seg("One task", "speak", 40,
            "Open your eyes. Name the one task for this block. Just one. [pause 5s] Now its very first action. Small and physical. Open the file. Write the heading.",
            "One task · its first physical action"),
        seg("Open it", "speak", 20,
            "Open it now. [pause 3s] Start with that first action. Everything else can wait.",
            "Open it · start", style="motivational"),
    ],
    notes=[
        ("Why a primer", "Even a single short guided meditation improved attention in people who had never meditated (Norris et al. 2018). Counting breaths gives the mind one simple job before the real one."),
        ("One task, one first step", "Jumping straight in from another task leaves “attention residue” that hurts the next one (Leroy 2009). Closing everything else and naming one task and its first step gives attention a single place to go."),
    ])

add(practice("self-compassion-break", "Self-Compassion Break", "5 min · when you're hard on yourself", "mindfulness",
             "Name the pain, remember that others feel it too, and offer yourself the kindness you'd give a friend. "
             "After a failure, self-compassion made people try harder to improve, not less (Breines & Chen 2012).",
             soundscape="drone", tags="self-compassion;mistakes;kindness;emotions", collection="Anchors",
             symbol="heart", color="lavender"),
    [
        seg("Arrive", "speak", 30,
            "Sit comfortably and let your eyes close. [pause 3s] Bring to mind what's bothering you. A mistake. A harsh thought about yourself.",
            "What's bothering you?"),
        seg("Feel it", "speak", 50,
            "Let yourself feel it, a little. Where does it sit in your body? Chest… belly… throat? [pause 8s] Just notice.",
            "Where does it sit in your body?"),
        seg("A moment of suffering", "speak", 40,
            "Say to yourself, slowly: This is a moment of suffering. [pause 4s] Or, in your own words: This hurts. This is stress.",
            "“This is a moment of suffering.”"),
        seg("Part of life", "speak", 45,
            "Now: Suffering is part of life. [pause 4s] Other people feel this too. Right now, many people are struggling with something like this. You're not alone in it.",
            "“Suffering is part of life.” · you're not alone"),
        seg("Hand on heart", "speak", 45,
            "Put one or both hands on your heart, or wherever it feels soothing. Feel the warmth and the gentle pressure. [pause 8s] Breathe under your hands.",
            "Hands on your heart · feel the warmth"),
        seg("Kind to myself", "speak", 50,
            "Now say: May I be kind to myself. [pause 5s] And if it fits: May I give myself what I need. [pause 4s] May I accept myself as I am.",
            "“May I be kind to myself.”"),
        seg("As to a friend", "speak", 40,
            "If a good friend felt this way, what would you say to them? [pause 6s] Say it to yourself. [pause 10s] Take a breath, and open your eyes.",
            "What would you say to a friend?"),
    ],
    notes=[
        ("Three parts", "Kristin Neff describes self-compassion as mindfulness (this is hard), common humanity (others feel this too) and self-kindness (treating yourself as you'd treat a friend) (Neff 2003). The break walks through all three in a few minutes."),
        ("Not going soft", "Self-compassion doesn't lower your standards. After failing a hard test, people encouraged to be self-compassionate studied longer for a retest than people given a self-esteem boost (Breines & Chen 2012)."),
        ("Touch", "A hand on the heart – or any warm, supportive touch – is part of Neff's practice. If it feels awkward, a hand on your arm, or simply folded hands, works too."),
    ])

add(practice("urge-surfing", "Urge Surfing", "5 min · ride out a craving", "anchor",
             "Instead of fighting a craving or giving in, watch it rise, peak and fall like a wave while you breathe underneath. "
             "Smokers given a short urge-surfing instruction smoked fewer cigarettes the following week (Bowen & Marlatt 2009).",
             style="calm", soundscape="ocean", tags="craving;habits;smoking;phone;urges", collection="Anchors",
             symbol="water.waves", color="ember"),
    [
        seg("Pause", "speak", 25,
            "Pause. You don't have to act on this urge right now. [pause 3s] For five minutes, we'll just watch it.",
            "You don't have to act on it now"),
        seg("Find it", "speak", 40,
            "Where do you feel the urge in your body? Mouth, throat, chest, hands, belly? [pause 8s] What is it like? Tight, tingling, hot, restless?",
            "Where is it? · what is it like?"),
        seg("Rate it", "speak", 25,
            "How strong is it, from one to ten? [pause 5s] Just notice the number.",
            "Strength: 1–10"),
        seg("Ride the wave", "speak", 65,
            "Urges are like waves. They build… they peak… and they fall. [pause 4s] Imagine you're on a surfboard, riding this one. Not fighting it. Not giving in. [pause 6s] "
            "Keep watching the sensation. Notice it change.",
            "Build · peak · fall · ride it"),
        seg("Breathe under it", "breathe", 60,
            "Breathe under the wave. In for four… out for six.",
            "In 4 · out 6", breath="4-0-6-0"),
        seg("The peak", "speak", 25,
            "If it's getting stronger, that's the wave rising. Stay with it. It can't rise forever.",
            "Rising is part of the wave"),
        seg("Falling", "speak", 30,
            "Notice where it is now. Has it changed shape… moved… softened?",
            "Has it changed?"),
        seg("Rate again", "speak", 30,
            "Rate it again, from one to ten. [pause 5s] Whatever the number, you rode this wave. The next one will pass too.",
            "Strength now: 1–10 · you rode it"),
    ],
    notes=[
        ("The study", "College students who smoked received a brief instruction in urge surfing. Over the following week they smoked fewer cigarettes than a control group (Bowen & Marlatt 2009)."),
        ("Why waves", "Cravings rise, peak and pass – if you don't feed them. Each time you ride one out instead of acting on it, the habit loses a little strength. The idea comes from Alan Marlatt's relapse-prevention work (Marlatt & Gordon 1985)."),
    ])

add(practice("rain", "RAIN for Hard Feelings", "8 min · recognize, allow, investigate, nurture", "mindfulness",
             "Meet a hard feeling in four steps: Recognize, Allow, Investigate with kindness, Nurture. "
             "Turning toward a feeling with care loosens its grip, and even naming it calms the brain's alarm response (Lieberman et al. 2007).",
             soundscape="rain", tags="emotions;self-compassion;difficult;mindfulness", collection="Anchors",
             symbol="cloud.rain", color="lavender"),
    [
        seg("Arrive", "speak", 45,
            "Sit comfortably and let your eyes close. [pause 3s] Take a few slow breaths. [pause 8s] Bring to mind a situation that's been weighing on you. Not the hardest one.",
            "A situation that weighs on you · not the hardest"),
        seg("Recognize", "speak", 75,
            "Recognize. What's happening inside you right now? [pause 5s] Name it gently. Anxiety… hurt… anger… shame… sadness. [pause 6s] Just a word. It's fine if there's more than one.",
            "R · Recognize · name it"),
        seg("Allow", "speak", 80,
            "Allow. Let it be here, just as it is. You don't have to like it or fix it. [pause 5s] You might whisper: this belongs… or simply: yes. [pause 6s] Breathe, and let it be.",
            "A · Allow · let it be here"),
        seg("Investigate", "speak", 100,
            "Investigate, with kindness. Where do you feel it in your body? [pause 8s] What is it like? Tight, heavy, hot, hollow? [pause 8s] "
            "Ask the feeling: what are you believing? What do you need from me?",
            "I · Investigate with kindness · what does it need?"),
        seg("Nurture", "speak", 100,
            "Nurture. Sense what this hurting part of you needs. Reassurance? Forgiveness? Company? [pause 6s] Offer it. A hand on your heart. A few kind words. I'm here. It's okay. [pause 8s] "
            "Or imagine someone who loves you, offering it to you.",
            "N · Nurture · offer what's needed"),
        seg("After the rain", "speak", 65,
            "Now let go of doing anything. [pause 4s] Rest in the space that's left. [pause 6s] Notice who you are when you're not caught in the feeling.",
            "Rest in the space that's left"),
        seg("Return", "speak", 15,
            "When you're ready, open your eyes.",
            "Open your eyes"),
    ],
    notes=[
        ("Where it comes from", "RAIN was first taught by meditation teacher Michele McDonald and developed further by Tara Brach (Brach 2019, Radical Compassion). The four steps help you stop fighting a feeling and meet it with care."),
        ("Naming helps", "Putting a feeling into words – “this is fear” – reduced activity in the amygdala, the brain's alarm centre, in a brain-imaging study (Lieberman et al. 2007)."),
        ("Go gently", "Start with a medium-sized difficulty, not the hardest one. If a feeling becomes overwhelming, open your eyes, feel your feet and take a few long exhales."),
    ])

add(practice("leaves-on-a-stream", "Leaves on a Stream", "6 min · let thoughts float by", "mindfulness",
             "Place each thought on a leaf and watch it float downstream – a core exercise from Acceptance and Commitment Therapy. "
             "Seeing thoughts as passing words and pictures, not facts or orders, loosens their grip (Hayes et al. 1999).",
             soundscape="wind", tags="thoughts;rumination;defusion;act;mindfulness", collection="Anchors",
             symbol="leaf", color="forest"),
    [
        seg("Arrive", "speak", 30,
            "Sit comfortably and close your eyes, or look softly at the floor. [pause 3s] A few slow breaths.",
            "A few slow breaths"),
        seg("The stream", "speak", 50,
            "Imagine you're sitting beside a gentle stream. [pause 3s] Water flowing past. Leaves floating on the surface, drifting by. [pause 6s] Notice the sound of the water. The light.",
            "Sit beside a gentle stream"),
        seg("Leaves", "speak", 60,
            "Now, whenever a thought comes – a word, an image, a worry, a plan – place it on a leaf. [pause 3s] Watch it float downstream, at its own pace. [pause 6s] "
            "Then wait for the next one.",
            "Each thought on a leaf · let it float away"),
        seg("Keep going", "rest", 150,
            "Keep going. Pleasant thoughts, painful ones, even “this is boring” or “I'm doing it wrong”. Each one on a leaf.",
            "Every thought on a leaf · even “I'm doing it wrong”"),
        seg("On the bank", "speak", 50,
            "Notice that you can watch your thoughts without climbing onto them. [pause 4s] They come. They go. You stay on the bank.",
            "You stay on the bank"),
        seg("Return", "speak", 20,
            "Let the stream fade. Feel your body here. [pause 3s] Open your eyes.",
            "Open your eyes"),
    ],
    cues=[(200, "If you got swept away, that's normal. Notice it… and step back onto the bank."),
          (255, "No need to speed up the stream. Let the leaves go at their own pace.")],
    notes=[
        ("What it trains", "Leaves on a Stream is a cognitive-defusion exercise from Acceptance and Commitment Therapy (Hayes, Strosahl & Wilson 1999). The aim isn't to get rid of thoughts but to see them as thoughts – passing words and pictures – so they steer you less."),
        ("Getting hooked is part of it", "You will get swept along with a thought. Noticing that and stepping back onto the bank is the practice, not a failure."),
    ])

# ---------------------------------------------------------------- Situations
SITUATIONS.extend([
    ("Craving", "An urge for a cigarette, the phone, a snack.", "urge-surfing;physiological-sigh", "flame", "ember", "calm"),
    ("Before a big moment", "A match, a pitch, an exam, an important call.", "performance-rehearsal;box-breathing", "flag.checkered", "dawn", "motivational"),
    ("Hard on myself", "Harsh inner critic after a mistake.", "self-compassion-break;rain", "heart", "lavender", "calm"),
])
