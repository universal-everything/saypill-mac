import Foundation
import Testing
@testable import SayPillKit

/// The left sides are what the two speech models wrote for spoken examples.
@Suite struct SpokenListsTests {
    private func written(_ text: String) -> String? {
        SpokenLists.find(in: text).map { [$0.before, $0.text].filter { !$0.isEmpty }.joined(separator: "\n") + ($0.after.isEmpty ? "" : "\n\n" + $0.after) }
    }
    private static let plan = "1. Call Anna\n2. Book the hotel\n3. Send the invoice", plan2 = "1. Anna anrufen\n2. Das Hotel buchen\n3. Die Rechnung schicken"

    @Test(arguments: [
        ("For tomorrow, first call Anna. Second, book the hotel. Third, send the invoice.", "For tomorrow:\n" + plan),
        ("For tomorrow, first call Anna, second book the hotel, third, send the invoice.", "For tomorrow:\n" + plan),
        ("For tomorrow. First, call Anna. Second, book the hotel. Third, send the invoice.", "For tomorrow:\n" + plan),
        ("First, call Anna. Second, book the hotel. Third, send the invoice.", plan),
        ("First call Anna, second book the hotel, third send the invoice.", plan),
        ("1. Call Anna. 2. Book the hotel. 3. Send the invoice.", plan),
        ("Number one, milk. Number two, eggs. Number three, bread.", "1. Milk\n2. Eggs\n3. Bread"),
        ("Number one Milk, Number two Eggs, Number three Bread.", "1. Milk\n2. Eggs\n3. Bread"),
        ("We need number one milk, number two, eggs, number three bread.", "We need:\n1. Milk\n2. Eggs\n3. Bread"),
        ("We need number 1 milk, number 2, eggs, number 3 bread.", "We need:\n1. Milk\n2. Eggs\n3. Bread"),
        ("Point one, the budget is too small. Point two, we start too late.", "1. The budget is too small\n2. We start too late"),
        ("Firstly, the price is too high, secondly, nobody asked for it, and finally, we have no time.", "1. The price is too high\n2. Nobody asked for it\n3. We have no time"),
        ("There are three reasons. First, it's cheap, second, it's fast, and third, everybody likes it. Let me know what you think.", "There are three reasons:\n1. It's cheap\n2. It's fast\n3. Everybody likes it\n\nLet me know what you think."),
        ("Für morgen. Erstens, Anna anrufen, zweitens, das Hotel buchen, drittens, die Rechnung schicken.", "Für morgen:\n" + plan2),
        ("Erstens Anna anrufen, zweitens das Hotel buchen, drittens die Rechnung schicken.", plan2),
        ("1. Anna anrufen, 2. Das Hotel buchen. 3. Die Rechnung schicken.", plan2),
        ("Nummer 1 Milch, Nummer 2, Eier, Nummer 3, Brot.", "1. Milch\n2. Eier\n3. Brot"),
        ("Nummer 1 Milch. Nummer 2 Eier. Nummer 3. Brot.", "1. Milch\n2. Eier\n3. Brot"),
        ("Wir brauchen Punkt 1 Milch, Punkt 2 Eier, Punkt 3 Brot.", "Wir brauchen:\n1. Milch\n2. Eier\n3. Brot"),
    ]) func numbers(said: String, list: String) { #expect(written(said) == list) }

    @Test(arguments: [
        ("We need bullet point milk, bullet point eggs, bullet point bread.", "We need:\n• Milk\n• Eggs\n• Bread"),
        ("My plan is this, bullet point. Call the bank about the new account, bullet point. Write to Daniel, bullet point. Clean the kitchen, end of list. See you tomorrow.", "My plan is this:\n• Call the bank about the new account\n• Write to Daniel\n• Clean the kitchen\n\nSee you tomorrow."),
        ("My plan is this. Bullet point. Call the bank. Bullet point. Write to Daniel. End of list. See you tomorrow. Bye.", "My plan is this:\n• Call the bank\n• Write to Daniel\n\nSee you tomorrow. Bye."),
        ("My plan is this, bullet point, call the bank, bullet point, write to Daniel, end of list, see you tomorrow.", "My plan is this:\n• Call the bank\n• Write to Daniel\n\nSee you tomorrow."),
        ("Bullet point milk.", "• Milk"),
        ("Bullet point milk, bullet point iPhone, bullet point daniel@example.com, and bullet point 3 eggs.", "• Milk\n• iPhone\n• daniel@example.com\n• 3 eggs"),
        ("Bullet point. Call Anna. She is at home today. Bullet point. Write to Daniel.", "• Call Anna. She is at home today.\n• Write to Daniel."),
        ("Bullet point is it raining? Bullet point really!", nil),
        ("Wir brauchen Stichpunkt Milch, Stichpunkt Eier, Stichpunkt Brot.", "Wir brauchen:\n• Milch\n• Eier\n• Brot"),
        ("Mein Plan. Aufzählungspunkt. Bei der Bank anrufen. Aufzählungspunkt. An Daniel schreiben. Ende der Liste. Bis morgen.", "Mein Plan:\n• Bei der Bank anrufen\n• An Daniel schreiben\n\nBis morgen."),
        ("Bullet Point Milch, Bullet Point Eier, Bullet Point Brot.", "• Milch\n• Eier\n• Brot"),
        ("Spiegelstrich Milch, Spiegelstrich Eier.", "• Milch\n• Eier"),
    ] as [(String, String?)]) func bullets(said: String, list: String?) { #expect(written(said) == list) }

    @Test(arguments: [
        "First I went home, then I slept.", "We need milk, eggs and bread.", "First, call Anna. Second, book the hotel.",
        "The bullet point on page 3 is wrong, and the first bullet point too.", "Make every bullet point short, and the last bullet point even shorter.", "I like bullet points, but not too many bullet points.",
        "She came first, Anna second and Tom third.", "First was Tom, second was Anna, third was Lisa.", "First place goes to Tom, second place goes to Anna, third place goes to Lisa.",
        "He is number one, she is number two.", "You are my number one, number two is Tom.", "One, two, three, go!", "First, second, third.", "Version 2.0.7 is better than 2.0.5.", "It starts on page 1. 2. is empty.",
        "We play in first, second, and third gear.", "Chapter 1. 3. Something else.",
        "Es gibt drei Gründe. Erstens ist es günstig, zweitens ist es schnell und drittens mögen es alle. Sag mir, was du denkst.",
        "Erstens brauche ich Milch, zweitens brauche ich Eier, drittens brauche ich Brot.",
        "Als erstes rufe ich Anna an, als zweites buche ich das Hotel, als drittes schicke ich die Rechnung.", "Erst war ich zu Hause, dann habe ich geschlafen.", "Der erste Stichpunkt auf Seite 3 ist falsch.",
        "Am 1. Mai fahre ich weg, 2. Juni bin ich zurück.", "1. Mai, 2. Juni und 3. Juli passen mir.", "Wir haben zwei Stichpunkte, und die Stichpunkte sind kurz.",
    ]) func noList(said: String) { #expect(written(said) == nil) }

    @Test(arguments: [
        ("My list is bananas, bread, go to the office, back home.", "My list is:\n• Bananas\n• Bread\n• Go to the office\n• Back home"),
        ("Okay, meine Liste ist Bananen, Brot, ins Büro gehen, zurück nach Hause.", "Okay, meine Liste ist:\n• Bananen\n• Brot\n• Ins Büro gehen\n• Zurück nach Hause"),
        ("We need bullet points. Tom has to go home, Kate has to sleep, and Mom should stay in bed.", "We need:\n• Tom has to go home\n• Kate has to sleep\n• Mom should stay in bed"),
        ("Wir brauchen Bullet Points, Tom muss nach Hause, Kata muss schlafen und die Mutter müsste eigentlich im Bett bleiben.", "Wir brauchen:\n• Tom muss nach Hause\n• Kata muss schlafen\n• Die Mutter müsste eigentlich im Bett bleiben"),
        ("List for tomorrow. Call Anna, talk to my friend, go home.", "List for tomorrow:\n• Call Anna\n• Talk to my friend\n• Go home"),
        ("Liste für morgen, Anna anrufen, mit Daniel reden, nach Hause gehen.", "Liste für morgen:\n• Anna anrufen\n• Mit Daniel reden\n• Nach Hause gehen"),
        ("Call Anna, talk to my friend, go home as a list.", "• Call Anna\n• Talk to my friend\n• Go home"),
        ("Anna anrufen, mit Daniel reden, nach Hause gehen, als Liste.", "• Anna anrufen\n• Mit Daniel reden\n• Nach Hause gehen"),
        ("For tomorrow, call Anna, talk to my friend, go home, as a list. See you.", "For tomorrow:\n• Call Anna\n• Talk to my friend\n• Go home\n\nSee you."),
        ("It was great. We need milk, eggs, and bread as bullet points.", "It was great. We need:\n• Milk\n• Eggs\n• Bread"),
        ("Wir brauchen Milch, Eier und Brot als Liste.", "Wir brauchen:\n• Milch\n• Eier\n• Brot"),
        ("Shopping list Milk, Eggs, Bread and Butter.", "Shopping list:\n• Milk\n• Eggs\n• Bread\n• Butter"),
        ("Einkaufsliste Milch, Eier, Brot und Butter", "Einkaufsliste:\n• Milch\n• Eier\n• Brot\n• Butter"),
        ("Bullet points Milk, eggs, bread.", "• Milk\n• Eggs\n• Bread"), ("Stichpunkte: Milch, Eier, Brot.", "• Milch\n• Eier\n• Brot"),
        ("Here is my to-do list. Call the bank, write to Daniel, clean the kitchen. See you tomorrow.", "Here is my to-do list:\n• Call the bank\n• Write to Daniel\n• Clean the kitchen\n\nSee you tomorrow."),
        ("Hier ist meine Todo-Liste. Bei der Bank anrufen, an Daniel schreiben, die Küche putzen. Bis morgen.", "Hier ist meine Todo-Liste:\n• Bei der Bank anrufen\n• An Daniel schreiben\n• Die Küche putzen\n\nBis morgen."),
        ("Please make a list milk, eggs, bread.", "• Milk\n• Eggs\n• Bread"), ("Mach eine Liste. Milch, Eier, Brot.", "• Milch\n• Eier\n• Brot"),
        ("Wir brauchen Stichpunkt Milch, Käse, Brot und Baguette.", "Wir brauchen:\n• Milch\n• Käse\n• Brot\n• Baguette"),
        ("Wir brauchen Stichpunkt: Milch, Käse, Brot und Baguette.", "Wir brauchen:\n• Milch\n• Käse\n• Brot\n• Baguette"),
        ("Stichpunkt Milch, Käse, Brot.", "• Milch\n• Käse\n• Brot"), ("Bullet point milk, eggs, bread. See you.", "• Milk\n• Eggs\n• Bread\n\nSee you."),
        ("We need bullet point milk, eggs, bread.", "We need:\n• Milk\n• Eggs\n• Bread"),
        ("Make a shopping list. Milk, eggs, bread.", "Shopping list:\n• Milk\n• Eggs\n• Bread"),
        ("Für morgen als Stichpunkte. Anna anrufen, das Hotel buchen, die Rechnung schicken.", "Für morgen:\n• Anna anrufen\n• Das Hotel buchen\n• Die Rechnung schicken"),
        ("Okay, bullet points. Call Anna. Write to Tom. Clean the kitchen.", "• Call Anna\n• Write to Tom\n• Clean the kitchen"),
        ("My list is milk, eggs, bread, end of list, see you tomorrow.", "My list is:\n• Milk\n• Eggs\n• Bread\n\nSee you tomorrow."),
        ("My list is call Anna, buy milk, write to Tom and Lisa.", "My list is:\n• Call Anna\n• Buy milk\n• Write to Tom and Lisa"),
        ("The guest list is Anna, Tom, Lisa and Daniel.", "The guest list is:\n• Anna\n• Tom\n• Lisa\n• Daniel"),
    ]) func announced(said: String, list: String) { #expect(written(said) == list) }

    @Test(arguments: [
        "My list is long, boring and old.", "My list is long, boring, and old.", "Meine Liste ist lang, langweilig und alt.",
        "The list is on the table, next to the milk, the eggs, and the bread.", "Die Liste liegt auf dem Tisch, neben der Milch, den Eiern und dem Brot.",
        "I lost my list. Then I went home, ate something, and slept.", "This is my list. I wrote it yesterday, I like it, and I keep it.", "Here is the list. If you have questions, call me, or write to Tom.",
        "This is my list, not yours, and I like it.", "I'll send you the names, the dates and the places as a list.", "Ich schicke dir die Namen, Daten und Orte als Liste.", "Tom sent us names, dates and places as a list.",
        "Can you give me a list of people, places and things?", "She is on the list, he isn't, and I don't care.", "For tomorrow, call Anna, talk to my friend, go home.", "Für morgen: Tom anrufen, Kata anrufen, Milo streicheln.",
        "Does this have the bullet point list feature too?", "I like bullet points, short words, and clear texts.", "Bullet points are short, clear and useful.", "Okay, ich brauche Bananen, Brot, wir müssen Käse kaufen, morgen will ich noch was anderes machen und ich will ins Bett.",
        "Die Spezialisten, Anna und Tom, kommen morgen.", "Everybody can see the price list, the menu, and the map.", "The list of names is ready, and we can start, or wait.",
    ]) func notAnnounced(said: String) { #expect(written(said) == nil) }

    @Test func aStoryKeepsItsFullStop() {
        #expect(SpokenLists.find(in: "It was raining. Bullet point milk, bullet point eggs.")?.before == "It was raining.")
        #expect(SpokenLists.find(in: "What do we need? Bullet point milk, bullet point eggs.")?.before == "What do we need?")
    }
    @Test func marks() {
        #expect(SpokenLists.split("12. Milk") == ("12. ", "Milk")); #expect(SpokenLists.split("• Milk") == ("• ", "Milk")); #expect(SpokenLists.split("2.5 liters") == ("", "2.5 liters"))
    }
    /// The time this thread computes, without the waiting for other tests on a busy Mac.
    private func seconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
    @Test func veryLongTextStaysQuick() {
        let long = Array(repeating: "This is the first thing I said, and a second one, and number two of them is on page 3.", count: 2_500).joined(separator: " "), started = seconds()
        #expect(SpokenLists.find(in: long) == nil); #expect(seconds() - started < 1.5)
        let lists = Array(repeating: "I lost my list, and the list is on the table as a list, next to the bullet points in my room.", count: 2_300).joined(separator: " "), again = seconds()
        _ = SpokenLists.find(in: lists); let took = seconds() - again; #expect(took < 1.5)
    }
}
