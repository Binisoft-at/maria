"""Maria's built-in library, written as data.

Run `python3 scripts/seed/build_seed.py` to regenerate:
  - docs/examples/maria-library.csv  (the same format an AI produces)
  - Packages/MariaCore/Sources/MariaCore/SeedLibrary.swift
"""

P = "practice"; S = "segment"; C = "cue"; N = "note"; SIT = "situation"


def practice(pid, title, subtitle, kind, text, *, style="", soundscape="", tags="", collection="", symbol="", color="", priority="", voice=""):
    return dict(type=P, practice_id=pid, title=title, subtitle=subtitle, kind=kind, text=text, style=style,
                soundscape=soundscape, tags=tags, collection=collection, symbol=symbol, color=color,
                priority=priority, voice=voice)


def seg(title, kind, seconds, text="", caption="", breath="", bell="", style=""):
    return dict(title=title, kind=kind, seconds=seconds, text=text, caption=caption, breath=breath, bell=bell, style=style)


ULTRA_NOTES = [
    ("Nothing to do", "Nothing to do · Nothing to solve · Nothing to control · Nothing to prove."),
    ("Before every break (10 s)", "Write the next step of your task on paper – then your mind can drop it. Phone face down, eyes off the screen."),
    ("No “me”", "Swap the grammar to step out of the story:\n“I’m stressed” → “Stress is here.”\n“My problem” → “A problem.”\n“I’m thinking” → “Thinking is happening.”"),
    ("Label, don’t follow", "One word, only when a thought pulls you in.\n“So much work left.” → Planning\n“What if it fails?” → Worry\n“Should have done it differently.” → Remembering\n“I’m not productive enough.” → Judging\n“What will my future look like?” → Imagining\n“Am I doing this right?” → Evaluating\n“I need to stop thinking.” → Controlling\nAny story about me → Story"),
    ("Wander, don’t ruminate", "Watch the river – don’t swim in it.\nAllow: associations, images · random memories · ideas that just appear · silence, emptiness · emotions, sensations.\nDon’t pursue: problem-solving · planning · self-evaluation · inner debates · replaying talks · forcing silence."),
    ("Skip in the mental part", "Breath counting or hard focus (that’s attention work, not rest), phone, podcasts, music with lyrics."),
    ("Permission", "Rest is not a performance task. You don’t have to get better at it – you just have permission to do nothing."),
]

PRACTICES = []


def add(p, segments, cues=(), notes=()):
    PRACTICES.append((p, segments, list(cues), list(notes)))


# ---------------------------------------------------------------- Ultra-Rest
add(practice("ultra-rest-short", "Ultra-Rest · Short Break", "8 min · after 50 min of work", "break",
             "Break protocol between work blocks: relax the body, let the mind drift – no story, no “me” – then move. 3 min Ultra-Rest + 5 min workout.",
             style="meditative", soundscape="rain", tags="work;break;rest;ultra-rest", collection="Ultra-Rest",
             symbol="cup.and.saucer", color="stillwater", priority="3"),
    [
        seg("Next step on paper", "speak", 15,
            "Write down the next step of your task. [pause 6s] Phone face down. Eyes off the screen.",
            "Write the next step on paper – then your mind can drop it."),
        seg("Release", "speak", 30,
            "Release. Two short inhales through the nose… and one long exhale. [pause 4s] Once more. [pause 4s] Drop the shoulders. Unclench the jaw. Soften the eyes and the tongue. Let the body feel heavy.",
            "2–3 slow sighs · drop shoulders · unclench jaw · soften eyes and tongue", bell="start"),
        seg("Passive awareness", "rest", 120,
            "Let your gaze rest softly out the window. The sky… the trees… the distance. Or simply close your eyes. [pause 3s] Stop steering the breath. Stop steering attention. [pause 2s] Let thoughts, images and sounds come and go on their own. [pause 3s] If one pulls you in, give it one word. Planning. Worry. Remembering. And let it pass.",
            "Soft gaze or eyes closed · if a thought pulls you in, label it in one word"),
        seg("Simply rest", "rest", 30,
            "Drop even the labeling. [pause 2s] Feel the weight of your body. Your feet on the ground. [pause 6s] Slowly open your eyes… and stand up.",
            "Feel your weight and your feet · open your eyes slowly · stand up"),
        seg("Workout", "activity", 300,
            "Workout. Five minutes. Go straight into it.",
            "Go straight into it. Then back to work.", bell="start", style="motivational"),
    ],
    cues=[(105, "Watch the river… don't swim in it."),
          (140, "Nothing to do. Nothing to solve. Nothing to control."),
          (345, "Halfway. Keep moving."),
          (465, "Thirty seconds."),
          (483, "And done. Back to work.")],
    notes=ULTRA_NOTES)

add(practice("ultra-rest-long", "Ultra-Rest · Long Break", "16 min · after 100 min of work", "break",
             "The long version: 6 min Ultra-Rest with body scan, doing nothing and defusing the problem – then 10 min workout.",
             style="meditative", soundscape="rain", tags="work;break;rest;ultra-rest", collection="Ultra-Rest",
             symbol="cup.and.saucer.fill", color="stillwater", priority="3"),
    [
        seg("Next step on paper", "speak", 15,
            "Write down the next step of your task. [pause 6s] Phone face down. Eyes off the screen.",
            "Write the next step on paper – then your mind can drop it."),
        seg("Release", "speak", 30,
            "Release. Two short inhales through the nose… and one long exhale. [pause 4s] Again. [pause 4s] Now breathe normally, with slightly longer exhales. [pause 2s] Let go of muscle tension.",
            "Same sighs · then normal breathing with slightly longer exhales", bell="start"),
        seg("Body scan", "speak", 60,
            "A gentle body scan, head to feet. [pause 2s] The forehead… the eyes… the jaw. [pause 4s] Neck and shoulders. [pause 4s] Arms and hands. [pause 4s] Chest and belly. [pause 4s] Hips, legs… and feet. [pause 2s] On each exhale, let one area go heavy. Don't force it.",
            "Head to feet · on each exhale let one area go heavy"),
        seg("Do nothing", "rest", 180,
            "Now, do nothing. No task. No target. [pause 2s] Wandering is fine. [pause 3s] When you notice you're steering, solving, or ruminating… drop the effort. That's the only rule.",
            "No task, no target · when you notice steering, drop the effort"),
        seg("Defuse", "speak", 60,
            "Take whatever problem is around. [pause 2s] “I'm stuck with X” becomes: there is a problem about X. [pause 3s] Put it on a table across the room. [pause 3s] Seen… not held.",
            "“I’m stuck with X” → “There is a problem about X” · seen, not held"),
        seg("Rest & return", "rest", 30,
            "No technique. Just be. [pause 12s] One breath. [pause 3s] Open your eyes, and stand up.",
            "Just be · one breath · open your eyes · stand up"),
        seg("Workout", "activity", 600,
            "Workout. Ten minutes. Go straight into it.",
            "Go straight into it. Then back to work.", bell="start", style="motivational"),
    ],
    cues=[(195, "Nothing to do. Nothing to prove."),
          (255, "Watch the river… don't swim in it."),
          (323, "“I'm stressed” becomes: stress is here."),
          (675, "Halfway. Keep going."),
          (945, "Thirty seconds left."),
          (963, "And done. Back to work.")],
    notes=ULTRA_NOTES)

# ---------------------------------------------------------------- Quick resets
add(practice("micro-break", "Micro Break", "2 min · eyes, breath, shoulders", "break",
             "A tiny reset for between meetings: far gaze for the eyes, two sighs for the nervous system, shoulders for the body.",
             style="calm", tags="work;quick;eyes", collection="Quick Resets", symbol="eye", color="mist"),
    [
        seg("Look far", "speak", 30, "Look away from the screen. Find the farthest point you can see. [pause 2s] Let your eyes go soft and wide.", "Farthest point you can see · soft, wide eyes"),
        seg("Two sighs", "breathe", 18, "Two sighs. Double inhale… long exhale.", "Double inhale through the nose · long exhale", breath="2+1-0-6"),
        seg("Shoulders", "activity", 42, "Roll your shoulders back, slowly. [pause 3s] Now tilt the head, ear to shoulder. Each side.", "Shoulder rolls · ear to shoulder, each side"),
        seg("Return", "rest", 30, "One more breath. [pause 2s] Notice the next step. Then begin.", "One breath · next step · begin"),
    ])

add(practice("walk-reset", "Walk & Reset", "10 min · walking break", "movement",
             "Walk without a destination. The body moves, the mind gets to wander.",
             style="calm", soundscape="wind", tags="work;break;walk", collection="Quick Resets", symbol="figure.walk", color="forest"),
    [
        seg("Stand up", "speak", 20, "Stand up. Leave the phone in your pocket. Start walking, slowly.", "Phone stays in the pocket"),
        seg("Walk", "activity", 480, "Eight minutes of walking. Nowhere to get to.", "Nowhere to get to", bell="start"),
        seg("Arrive", "rest", 100, "Stand still. Three slow breaths. [pause 12s] What's the one next step? [pause 4s] Begin.", "Three slow breaths · one next step"),
    ],
    cues=[(140, "Notice your feet. Heel… roll… toe."),
          (260, "Let the shoulders drop and swing."),
          (380, "Notice the sounds around you, near and far."),
          (470, "Thirty seconds. Start heading back.")])

# ---------------------------------------------------------------- Breathing
add(practice("box-breathing", "Box Breathing", "4 min · in 4 · hold 4 · out 4 · hold 4", "breathing",
             "Used by pilots and athletes to stay steady under pressure. Four equal sides.",
             style="calm", soundscape="ocean", tags="focus;calm;pressure", collection="Breathwork;Quick Resets", symbol="square", color="ocean"),
    [
        seg("Arrive", "speak", 20, "Sit tall and soft. We'll breathe in a square: in for four, hold for four, out for four, hold for four."),
        seg("Box breathing", "breathe", 192, "", "Follow the circle", breath="4-4-4-4"),
        seg("Settle", "rest", 28, "Let the breath go back to its own rhythm. [pause 2s] Notice how you feel."),
    ])

add(practice("relax-478", "4-7-8 Wind Down", "5 min · for falling asleep", "breathing",
             "Long holds and an even longer exhale switch the body into rest mode.",
             style="sleepy", soundscape="night", tags="sleep;evening;calm", collection="Breathwork;Evenings & Sleep", symbol="moon.zzz", color="night"),
    [
        seg("Prepare", "speak", 25, "Rest the tip of the tongue behind the upper teeth. In through the nose for four, hold for seven, out through the mouth for eight."),
        seg("4-7-8", "breathe", 228, "", "In 4 · hold 7 · out 8", breath="4-7-8"),
        seg("Let go", "rest", 47, "Now breathe naturally. [pause 2s] Let the body get heavier with every exhale."),
    ])

add(practice("physiological-sigh", "Physiological Sigh", "2 min · fastest calm-down", "breathing",
             "A double inhale re-opens the lungs, a long exhale slows the heart. The quickest known way to calm down.",
             style="calm", tags="stress;quick;calm", collection="Breathwork;Quick Resets", symbol="wind", color="ocean"),
    [
        seg("How it works", "speak", 12, "Two inhales through the nose… then a long, slow exhale through the mouth."),
        seg("Sighs", "breathe", 99, "", "Double inhale · long exhale", breath="2+1-0-6"),
        seg("Done", "rest", 9, "Good. That's the fastest way back to calm."),
    ])

add(practice("coherent-breathing", "Coherent Breathing", "6 min · 5.5 breaths a minute", "breathing",
             "Breathing at about 5.5 breaths per minute brings heart rate and breath into a smooth, coherent rhythm.",
             style="calm", soundscape="ocean", tags="balance;calm;hrv", collection="Breathwork", symbol="heart.circle", color="ocean"),
    [
        seg("Arrive", "speak", 20, "Breathe in for five and a half seconds… and out for five and a half. Just follow the circle."),
        seg("Coherence", "breathe", 330, "", "In 5.5 · out 5.5", breath="5.5-5.5"),
        seg("Close", "rest", 10, "Notice the calm. Keep it with you."),
    ])

# ---------------------------------------------------------------- Meditation & mindfulness
add(practice("morning-arrival", "Morning Arrival", "10 min · start the day grounded", "mindfulness",
             "Arrive in breath, body and sound – then let one word for the day appear.",
             style="meditative", soundscape="drone", tags="morning;intention", collection="Mornings", symbol="sunrise", color="dawn"),
    [
        seg("Arrive", "speak", 45, "Good morning. Find a comfortable seat… and let your eyes close. [pause 3s] Nothing to fix yet. Just arrive."),
        seg("Breath", "speak", 120, "Notice the breath, without changing it. [pause 3s] The cool air coming in… the warm air going out."),
        seg("Body", "speak", 120, "Now feel the whole body at once. Its weight. Its warmth. [pause 3s] Let the face soften."),
        seg("Sounds", "speak", 90, "Open your attention to sound. Near… and far. [pause 3s] Let sounds come and go, like weather."),
        seg("Intention", "speak", 105, "Ask quietly: how do I want to meet today? [pause 4s] Let one word appear. Don't search for it."),
        seg("Return", "speak", 120, "Hold that word lightly. [pause 3s] Take one deeper breath… and when you're ready, open your eyes."),
    ],
    cues=[(115, "If the mind wanders, that's fine. Gently come back.")])

add(practice("three-minute-space", "Three-Minute Breathing Space", "3 min · notice, gather, widen", "mindfulness",
             "A classic from mindfulness-based therapy: an hourglass of attention – wide, narrow, wide.",
             style="calm", tags="quick;stress;mindfulness", collection="Quick Resets", symbol="hourglass", color="sage"),
    [
        seg("Awareness", "speak", 60, "Step one: what's here right now? Thoughts… feelings… sensations. Just notice. No need to change anything."),
        seg("Gathering", "speak", 60, "Step two: gather your attention on the breath. The belly rising… and falling. [pause 3s] Each breath an anchor."),
        seg("Expanding", "speak", 60, "Step three: widen your attention to the whole body. Posture, face, hands. [pause 3s] Take this wider awareness into the next moment."),
    ])

add(practice("loving-kindness", "Loving-Kindness", "8 min · metta", "meditation",
             "Warmth for yourself, then in widening circles – loved ones, strangers, difficult people, everyone.",
             style="meditative", soundscape="drone", tags="heart;kindness", collection="Evenings & Sleep", symbol="heart", color="dawn"),
    [
        seg("Arrive", "speak", 60, "Settle in and close your eyes. [pause 3s] Bring a small smile to the face, even if it feels a bit silly."),
        seg("Yourself", "speak", 120, "Bring yourself to mind, as you are today. [pause 3s] Silently offer: May I be safe. [pause 4s] May I be well. [pause 4s] May I be at ease."),
        seg("Someone you love", "speak", 90, "Now picture someone you love easily. See their face. [pause 3s] May you be safe. May you be well. May you be at ease."),
        seg("Someone neutral", "speak", 75, "Now someone neutral. A neighbour, a cashier. [pause 3s] May you be safe. May you be well."),
        seg("Someone difficult", "speak", 75, "If it feels okay, someone difficult. Not the hardest one. [pause 3s] May you be safe. May you be at ease."),
        seg("Everyone", "speak", 60, "And finally, everyone, everywhere. [pause 3s] May all beings be safe. May all beings be at ease."),
    ])

add(practice("body-scan-sleep", "Body Scan for Sleep", "15 min · lying down", "sleep",
             "Travel slowly from the feet to the head. Each part gets heavy and warm. Fall asleep whenever you like.",
             style="sleepy", soundscape="ocean", tags="sleep;evening;body", collection="Evenings & Sleep", symbol="bed.double", color="night"),
    [
        seg("Settle", "speak", 60, "Lie down, or lean back. Let the bed hold you. [pause 3s] There's nowhere else to be. [pause 3s] Let the breath slow down by itself… longer on the way out."),
        seg("Feet & legs", "speak", 150, "Bring your attention to your feet. [pause 3s] The heels… the soles… the toes. [pause 4s] Let them be heavy. [pause 5s] Now the calves… the knees… the thighs. [pause 4s] With every exhale, the legs sink a little deeper."),
        seg("Hips & belly", "speak", 150, "Move up into the hips and the lower back. [pause 4s] Let the pelvis rest. [pause 4s] Feel the belly rise… and fall. [pause 5s] Nothing to hold in. Let it be soft."),
        seg("Chest & back", "speak", 150, "Now the chest. Notice the ribs widening on the in-breath. [pause 4s] The upper back, against the bed. [pause 4s] The heart, beating on its own. You don't have to do anything."),
        seg("Arms & hands", "speak", 120, "Let your attention flow down the arms. [pause 3s] Shoulders… elbows… wrists. [pause 4s] The palms. The fingers. Warm, heavy, still."),
        seg("Neck & face", "speak", 150, "The neck can let go now. [pause 4s] The jaw, loose. The tongue, resting. [pause 4s] The eyes, sinking back. The forehead, smooth. [pause 5s] Even the scalp can soften."),
        seg("Whole body", "speak", 120, "Now feel the whole body at once, one heavy, warm shape. [pause 5s] If thoughts come, let them drift by like clouds. [pause 5s] You can let go of this voice too. Sleep well."),
    ])

add(practice("open-awareness-timer", "Open Awareness Timer", "20 min · silent · bell every 5 min", "timer",
             "Unguided sitting, Insight-Timer style. A bowl at the start, a soft bell every five minutes, three bells at the end.",
             style="meditative", tags="silent;timer", collection="", symbol="timer", color="sand"),
    [
        seg("Silent sitting", "timer", 1200, "", "Just sit. Return when you notice you've left.", bell="start;every 5m"),
    ])

# ---------------------------------------------------------------- Prayer
add(practice("serenity-prayer", "Serenity Prayer", "3 min · accept, change, discern", "prayer",
             "The classic prayer, spoken slowly, with room to name what you can and can't change today.",
             style="prayerful", soundscape="drone", tags="prayer;acceptance", collection="Evenings & Sleep", symbol="hands.sparkles", color="dawn"),
    [
        seg("Be still", "speak", 30, "Let's be still for a moment. [pause 3s] Breathe in peace… breathe out worry."),
        seg("Prayer", "prayer", 60, "God, grant me the serenity to accept the things I cannot change… [pause 3s] the courage to change the things I can… [pause 3s] and the wisdom to know the difference.",
            "God, grant me the serenity to accept the things I cannot change, the courage to change the things I can, and the wisdom to know the difference."),
        seg("Reflection", "rest", 60, "Name one thing you cannot change today. [pause 6s] Now one thing you can."),
        seg("Amen", "rest", 30, "Let it rest in good hands. [pause 2s] Amen."),
    ])

add(practice("evening-gratitude", "Evening Gratitude", "5 min · end the day in thanks", "prayer",
             "Three small gifts, one person, and setting the day down.",
             style="prayerful", soundscape="bowls", tags="evening;gratitude;prayer", collection="Evenings & Sleep", symbol="sparkles", color="dusk"),
    [
        seg("Arrive", "speak", 45, "Let the day settle. Hands resting, eyes soft or closed. [pause 3s] Breathe out the rush of the day."),
        seg("Three gifts", "speak", 120, "Bring to mind three small gifts from today. A taste, a word, a moment of light. [pause 6s] Stay with each one for a breath. [pause 6s] Let thanks rise, in your own words."),
        seg("One person", "speak", 75, "Now one person you're grateful for. [pause 3s] Hold them in your heart, and bless them quietly."),
        seg("Letting go", "speak", 60, "Whatever didn't go well today… you can set it down for tonight. [pause 4s] It is enough. Amen."),
    ])

# ---------------------------------------------------------------- Anchors (situational)
add(practice("overwhelm-calm", "Overwhelm · Calm Down", "4 min · when everything is too much", "anchor",
             "Slow the body first, then shrink the world to one next step.",
             style="calm", soundscape="rain", tags="work;stress;overwhelm", collection="Anchors", symbol="tray.full", color="stillwater"),
    [
        seg("Stop", "speak", 20, "Stop for a moment. You don't have to solve everything right now."),
        seg("Sighs", "breathe", 45, "Two short inhales… one long exhale. Let's do it together.", "Double inhale · long exhale", breath="2+1-0-6"),
        seg("Name it", "speak", 60, "Name what's here, without the story. Not: I'm overwhelmed… but: overwhelm is here. [pause 3s] There are many tasks. That's all."),
        seg("One step", "speak", 75, "Now pick the one next step. Only one. Small enough to start in two minutes. [pause 4s] Everything else can wait on the table across the room."),
        seg("Begin", "rest", 40, "One breath. Then begin with that one step."),
    ])

add(practice("overwhelm-motivational", "Overwhelm · Back in Control", "3 min · energy instead of panic", "anchor",
             "The motivational twin: stand up, breathe strong, remember you've done hard things, commit to one block.",
             style="motivational", soundscape="drone", tags="work;stress;energy", collection="Anchors", symbol="bolt.heart", color="ember"),
    [
        seg("Stand", "speak", 20, "Stand up. Shake out your hands. Right now."),
        seg("Strong breath", "breathe", 36, "Strong breath in through the nose… quick out.", "In 4 · out 2", breath="4-0-2-0"),
        seg("Truth", "speak", 50, "Here's the truth: you've handled hard days before. This is just another list. [pause 2s] Lists get done one line at a time."),
        seg("Commit", "speak", 54, "Say your next step out loud. [pause 4s] Give it twenty-five focused minutes. Nothing else exists."),
    ],
    cues=[(152, "Go.")])

add(practice("hard-conversation", "Steady Before Speaking", "3 min · before a hard conversation", "anchor",
             "Ground the body, lengthen the exhale and get clear on what you want to say – and to hear.",
             style="calm", soundscape="drone", tags="people;courage", collection="Anchors", symbol="bubble.left.and.bubble.right", color="dusk"),
    [
        seg("Ground", "speak", 30, "Feel your feet on the floor. Your seat. Your hands. [pause 3s] You're here, and you're okay."),
        seg("Long exhales", "breathe", 60, "Breathe in for four… out for six.", "In 4 · out 6", breath="4-0-6-0"),
        seg("Intention", "speak", 60, "What do you want them to understand? One sentence. [pause 5s] And what do you want to understand about them?"),
        seg("Go gently", "rest", 30, "Slow voice. You can pause any time. [pause 2s] Go gently."),
    ])

add(practice("anger-cool", "Cool the Fire", "3 min · when anger spikes", "anchor",
             "Anger is allowed. Acting on it is optional. Long exhales cool the body so you can choose.",
             style="calm", soundscape="ocean", tags="anger;emotions", collection="Anchors", symbol="flame", color="ember"),
    [
        seg("Notice", "speak", 30, "Anger is here. It's allowed. [pause 2s] You don't have to act on it."),
        seg("Long exhales", "breathe", 60, "In for four… and out for eight, like cooling soup.", "In 4 · out 8", breath="4-0-8-0"),
        seg("Body", "speak", 50, "Find the heat in the body. Chest? Jaw? Hands? [pause 3s] Breathe into it, and let it be just a sensation."),
        seg("Choose", "speak", 40, "When it cools, ask: what do I actually need here?"),
    ])

add(practice("racing-thoughts", "Ground with 5-4-3-2-1", "4 min · for racing thoughts and anxiety", "anchor",
             "Move attention out of the head and into the senses, one by one.",
             style="calm", soundscape="rain", tags="anxiety;grounding", collection="Anchors", symbol="hand.raised", color="mist"),
    [
        seg("See", "speak", 40, "Name five things you can see. Slowly. [pause 15s]"),
        seg("Feel", "speak", 40, "Four things you can feel. The chair. Your clothes. The air. [pause 12s]"),
        seg("Hear", "speak", 40, "Three things you can hear. [pause 12s]"),
        seg("Smell", "speak", 30, "Two things you can smell… or would like to."),
        seg("Taste", "speak", 30, "One thing you can taste."),
        seg("Long exhales", "breathe", 60, "Now a few long exhales.", "In 4 · out 6", breath="4-0-6-0"),
    ])

add(practice("afternoon-lift", "Afternoon Lift", "3 min · beat the slump", "anchor",
             "Energizing breath, a little movement and a clear target for the rest of the day.",
             style="motivational", soundscape="drone", tags="energy;afternoon", collection="Anchors", symbol="battery.75", color="dawn"),
    [
        seg("Up", "speak", 20, "Up. Stand tall. Roll the shoulders back."),
        seg("Energize", "breathe", 48, "Breathe in deep for four… and out in two.", "In 4 · out 2", breath="4-0-2-0"),
        seg("Move", "activity", 60, "Thirty seconds of quick marching on the spot. Then reach high and stretch.", "March · reach high · stretch"),
        seg("Target", "speak", 52, "Look at what's left today. Pick the one thing that would make it a good day. [pause 3s] Go get it."),
    ])

SITUATIONS = [
    ("Between work blocks", "Every 50 minutes: a short Ultra-Rest. Every 100 minutes: the long one.", "ultra-rest-short;ultra-rest-long", "cup.and.saucer", "stillwater", "meditative"),
    ("Overwhelmed at work", "Too many tabs, too many tasks, a tight chest.", "overwhelm-calm;overwhelm-motivational;physiological-sigh", "tray.full", "ember", ""),
    ("Before a hard conversation", "Feedback, conflict, a difficult call.", "hard-conversation;box-breathing", "bubble.left.and.bubble.right", "dusk", ""),
    ("Can't fall asleep", "Lying awake, mind still running.", "relax-478;body-scan-sleep", "moon.zzz", "night", "sleepy"),
    ("Anger spike", "Something or someone pushed a button.", "anger-cool;physiological-sigh", "flame", "ember", ""),
    ("Racing thoughts", "Spiralling, worrying, can't settle.", "racing-thoughts;three-minute-space", "tornado", "mist", ""),
    ("Afternoon slump", "Heavy head, low energy, too much coffee already.", "afternoon-lift;micro-break", "battery.25", "dawn", "motivational"),
]

# ---------------------------------------------------------------- More modules
# Each module calls add(...) and appends to SITUATIONS. SEED_MODULES=world,visualize limits
# which ones load (handy while writing one module; never ship a seed built that way).
import os as _os  # noqa: E402

for _name in (_os.environ.get("SEED_MODULES") or "world,visualize").split(","):
    if _name.strip():
        __import__(_name.strip())
