import Foundation

/// The repo the `app` web fixtures are recorded from: a pet insurance app's iOS, Android, web and server code, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum AppRepo {
    private static let you = "Jordan Lee <you@example.com>"
    private static let claudeTrailer = "\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>"
    // after the last commit, so the worktree overview's last activity is the same on every run
    private static let changedAt = Date(timeIntervalSince1970: 1_700_000_000 + 60 * 60)

    private static let renewalView = "ios/PetCover/RenewalView.swift"
    private static let englishStrings = "ios/PetCover/en.lproj/Localizable.strings"
    private static let germanStrings = "ios/PetCover/de.lproj/Localizable.strings"
    private static let catalogPath = "ios/PetCover/Localizable.xcstrings"
    private static let renewalScreen = "android/app/src/main/java/com/petcover/RenewalScreen.kt"
    private static let reminderWorker = "android/app/src/main/java/com/petcover/ReminderWorker.kt"
    private static let englishResources = "android/app/src/main/res/values/strings.xml"
    private static let germanResources = "android/app/src/main/res/values-de/strings.xml"
    private static let pricing = "web/src/Pricing.tsx"
    private static let api = "web/src/api.ts"
    private static let webReminders = "web/src/reminders.js"
    private static let serverReminders = "server/reminders.py"
    private static let prices = "server/prices.py"

    /// Builds the history in a new temporary repo, on branch `main`, two commits ahead of its upstream, with an uncommitted edit and an untracked Kotlin file.
    public static func make() throws -> RepoBuilder {
        let repo = try RepoBuilder()
        do {
            try build(repo)
        } catch {
            try? repo.remove()
            throw error
        }
        return repo
    }

    private static func build(_ repo: RepoBuilder) throws {
        try repo.config("user.email", "you@example.com")
        try repo.write(renewalView, renewalViewText)
        try repo.write(englishStrings, englishStringsText)
        try repo.write(catalogPath, catalog(german: false, renamed: false))
        try repo.write(renewalScreen, renewalScreenText)
        try repo.write(englishResources, englishResourcesText)
        try repo.write("android/app/src/main/res/values/colors.xml", colors)
        try repo.write(pricing, pricingText)
        try repo.write(api, apiText)
        try repo.write(webReminders, webRemindersText)
        try repo.write(serverReminders, serverRemindersText)
        try repo.write(prices, pricesText)
        try repo.write("README.md", readme)
        try repo.commit("Start the app", author: you)

        try replace(
            #"Text("Your cover for \(plan.petName) ends on \(renewsOn, style: .date).")"#,
            with: #"Text("Good news: \(plan.petName) can stay covered. Renew by \(renewsOn, style: .date).")"#, in: renewalView, of: repo
        )
        try replace("Calendar.current.date(byAdding: .day, value: plan.daysLeft, to: Date())!", with: "plan.renewsOn", in: renewalView, of: repo)
        try replace(#"Text("Thanks for being with us.")"#, with: #"Text("Thanks for being with us.").bold()"#, in: renewalView, of: repo)
        try replace(#""Renew tapped for \(plan.id)""#, with: #""Renew button tapped for plan \(plan.id)""#, in: renewalView, of: repo)
        try replace(#"Text("We'll email you a receipt.")"#, with: #"Text("Done! We'll email your receipt in a minute.")"#, in: renewalView, of: repo)
        try replace(
            #"Text("Your cover ends in $days days")"#, with: #"Text("Good news: you can keep your cover. $days days left to renew.")"#,
            in: renewalScreen, of: repo
        )
        try replace(#""Showing renewal for ${plan.id}""#, with: #""Renewal screen shown for ${plan.id}""#, in: renewalScreen, of: repo)
        try replace(#""Your pet's cover is ending soon""#, with: #""Good news: you can renew your pet's cover""#, in: serverReminders, of: repo)
        try replace(
            "Your cover for {customer.pet} ends on {customer.renews_on}. Renew today to keep it as it is.",
            with: "Good news: {customer.pet} can stay covered for another year. Renew by {customer.renews_on} and nothing changes.",
            in: serverReminders, of: repo
        )
        try replace("Send the renewal reminder to one customer.", with: "Email one customer their renewal reminder.", in: serverReminders, of: repo)
        try replace(#""Sent a reminder to %s""#, with: #""Renewal reminder sent to %s""#, in: serverReminders, of: repo)
        try replace(
            "`${pet.name}'s cover ends on ${formatDate(renewsOn)}. Renew now to stay covered.`",
            with: "`Good news: ${pet.name} can stay covered for another year. Renew by ${formatDate(renewsOn)}.`",
            in: webReminders, of: repo
        )
        try repo.commit("Friendlier renewal reminder" + claudeTrailer, author: you)

        try repo.write(germanStrings, germanStringsText)
        try repo.write(germanResources, germanResourcesText)
        try repo.write(catalogPath, catalog(german: true, renamed: false))
        try repo.commit("Add German translations" + claudeTrailer, author: you)

        try replace(">\n        Get a quote\n", with: ">\n        See my price\n", in: pricing, of: repo)
        try replace(#"aria-label="Get a quote for your pet""#, with: #"aria-label="See the price for your pet""#, in: pricing, of: repo)
        try replace(#"className="btn btn-primary""#, with: #"className="btn btn-accent""#, in: pricing, of: repo)
        try repo.write(catalogPath, catalog(german: true, renamed: true))
        try replace(#"quote_button = "Get a quote";"#, with: #"quote_button = "See my price";"#, in: englishStrings, of: repo)
        try replace(#"<string name="quote_button">Get a quote</string>"#, with: #"<string name="quote_button">See my price</string>"#, in: englishResources, of: repo)
        try replace(
            #"<string name="quote_button">Angebot anfordern</string>"#, with: #"<string name="quote_button">Meinen Preis ansehen</string>"#,
            in: germanResources, of: repo
        )
        try repo.commit("Rename the quote button", author: you)

        try replace("""
              const monthly = round(yearly) / months;
              return round(monthly);
            """, with: """
              return round(yearly / months);
            """, in: api, of: repo)
        try replace("""
                monthly = round_price(Decimal(yearly)) / months
                return round_price(monthly)
            """, with: """
                return round_price(Decimal(yearly) / months)
            """, in: prices, of: repo)
        try repo.commit("Refactor the price calculation" + claudeTrailer, author: you)

        try repo.updateRef("refs/remotes/origin/main", to: "HEAD~2")
        // config only, never fetched
        try repo.config("remote.origin.url", "/fixtures/app-origin.git")
        try repo.config("remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
        try repo.config("branch.main.remote", "origin")
        try repo.config("branch.main.merge", "refs/heads/main")

        try replace(#"Button("Renew now")"#, with: #"Button("Renew my cover")"#, in: renewalView, of: repo)
        try repo.write(reminderWorker, reminderWorkerText)
        for path in [renewalView, reminderWorker] { try repo.touch(path, at: changedAt) }
    }

    private static func replace(_ old: String, with new: String, in path: String, of repo: RepoBuilder) throws {
        let current = try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
        guard current.contains(old) else {
            throw RepoBuilderError(arguments: ["edit", path], exitCode: 1, output: "\(path) doesn't contain \(old)")
        }
        try repo.write(path, current.replacingOccurrences(of: old, with: new))
    }

    private static let renewalViewText = ##"""
        import SwiftUI
        import os

        private let logger = Logger(subsystem: "com.petcover.app", category: "renewal")
        private let renewURL = URL(string: "https://petcover.example.com/renew")!

        struct RenewalView: View {
            let plan: Plan
            @State private var showingTerms = false
            @State private var confirmed = false

            private var renewsOn: Date {
                Calendar.current.date(byAdding: .day, value: plan.daysLeft, to: Date())!
            }

            var body: some View {
                VStack(spacing: 16) {
                    Image("logo")
                    Image(systemName: "pawprint.fill")
                    Text("Your cover for \(plan.petName) ends on \(renewsOn, style: .date).")
                        .font(.headline)
                    Text(NSLocalizedString("Renew before it ends", comment: "Shown above the renew button"))
                    Text("Thanks for being with us.")
                    Button("Renew now") {
                        logger.debug("Renew tapped for \(plan.id)")
                        UserDefaults.standard.set(true, forKey: "renewTapped")
                        confirmed = true
                    }
                    Button("Read the terms") { showingTerms = true }
                    Text(hint)
                }
                .alert("Renewal confirmed", isPresented: $confirmed) {
                    Button("OK") {}
                } message: {
                    Text("We'll email you a receipt.")
                }
                .sheet(isPresented: $showingTerms) {
                    Text(terms)
                }
            }

            private let terms = """
                Cover renews every year on the same date.
                You can cancel at any time \
                before it renews.
                """

            private var hint: String { #"Tap "Renew" to keep \#(plan.petName) covered."# }

            func badge(for status: String) -> String {
                let colors = ["active": "green", "lapsed": "red"]
                switch status {
                case "active":
                    print("Status is active")
                    return colors["active"] ?? "gray"
                default:
                    return "Lapsed"
                }
            }
        }

        """##

    private static let englishStringsText = #"""
        /* The renewal screen */
        "renew.title" = "Time to renew";
        "renew.reminder" = "Your cover for %@ ends soon.";

        // Buttons
        "renew_button" = "Renew now";
        quote_button = "Get a quote";

        "terms.body" = "Read the \"Cover terms\" before you renew.\nThey explain what's included.";
        "Thanks for being with us.";

        """#

    private static let germanStringsText = #"""
        /* The renewal screen */
        "renew.title" = "Zeit zum Verlängern";
        "renew.reminder" = "Ihr Schutz für %@ endet bald.";

        // Buttons
        "renew_button" = "Verlängern";
        quote_button = "Angebot anfordern";

        "terms.body" = "Lesen Sie die \"Versicherungsbedingungen\", bevor Sie verlängern.\nSie erklären, was enthalten ist.";
        "Thanks for being with us." = "Danke, dass Sie bei uns sind.";

        """#

    private indirect enum CatalogValue {
        case string(String)
        case number(Int)
        case object([(String, CatalogValue)])

        func written(indent: String = "") -> String {
            switch self {
            case .string(let text): return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
            case .number(let number): return String(number)
            case .object(let entries):
                let inner = indent + "  "
                if entries.isEmpty { return "{\n\n\(inner)}" }
                let lines = entries.map { "\(inner)\(CatalogValue.string($0.0).written()) : \($0.1.written(indent: inner))" }
                return "{\n" + lines.joined(separator: ",\n") + "\n\(indent)}"
            }
        }
    }

    private static func catalog(german: Bool, renamed: Bool) -> String {
        func unit(_ value: String) -> CatalogValue {
            .object([("stringUnit", .object([("state", .string("translated")), ("value", .string(value))]))])
        }
        func plural(_ one: String, _ other: String) -> CatalogValue {
            .object([("plural", .object([("one", unit(one)), ("other", unit(other))]))])
        }
        func summary(_ value: String, _ one: String, _ other: String) -> CatalogValue {
            let pets = CatalogValue.object([("argNum", .number(1)), ("formatSpecifier", .string("lld")), ("variations", plural(one, other))])
            return .object([("stringUnit", .object([("state", .string("translated")), ("value", .string(value))])), ("substitutions", .object([("pets", pets)]))])
        }
        func localized(_ languages: [(String, CatalogValue)]) -> CatalogValue {
            languages.isEmpty ? .object([]) : .object([("localizations", .object(languages))])
        }
        let quote = renamed ? ("See my price", "Meinen Preis ansehen") : ("Get a quote", "Angebot anfordern")
        let strings: [(String, CatalogValue)] = [
            ("%lld pets covered", localized(
                (german ? [("de", .object([("variations", plural("%lld Tier versichert", "%lld Tiere versichert"))]))] : [])
                    + [("en", .object([("variations", plural("%lld pet covered", "%lld pets covered"))]))]
            )),
            (quote.0, localized(german ? [("de", unit(quote.1))] : [])),
            ("Renew now", localized([("de", unit("Jetzt verlängern")), ("en", unit("Renew now"))])),
            ("renew.summary", localized(
                (german ? [("de", summary("%#@pets@ werden am %@ verlängert", "%arg Tier", "%arg Tiere"))] : [])
                    + [("en", summary("%#@pets@ renew on %@", "%arg pet", "%arg pets"))]
            )),
            ("Thanks for being with us.", localized(
                (german ? [("de", unit("Danke, dass Sie bei uns sind."))] : []) + [("en", unit("Thanks for being with us."))]
            )),
        ].sorted { $0.0.lowercased() < $1.0.lowercased() }
        let file = CatalogValue.object([("sourceLanguage", .string("en")), ("strings", .object(strings)), ("version", .string("1.0"))])
        return file.written() + "\n"
    }

    private static let renewalScreenText = #"""
        package com.petcover

        import android.util.Log
        import androidx.compose.foundation.layout.Column
        import androidx.compose.material3.Button
        import androidx.compose.material3.Text
        import androidx.compose.runtime.Composable

        private const val TAG = "RenewalScreen"

        @Composable
        fun RenewalScreen(plan: Plan, days: Int, onRenew: () -> Unit) {
            Log.d(TAG, "Showing renewal for ${plan.id}")
            Column {
                Text("Your cover ends in $days days")
                Text(text = "You're on the ${plan.name} plan")
                Button(onClick = onRenew) {
                    Text("Renew now")
                }
                Text(terms)
            }
        }

        private val terms = """
            Cover renews every year on the same date.
            You can cancel at any time.
        """.trimIndent()

        fun statusLabel(status: String): String {
            val separator = '"'
            println("Status: $status$separator")
            val extras = mapOf("plan" to "basic")
            return when (status) {
                "active" -> "Active"
                else -> "Lapsed"
            }
        }

        """#

    private static let reminderWorkerText = #"""
        package com.petcover

        import android.content.Context
        import androidx.core.app.NotificationCompat
        import androidx.core.app.NotificationManagerCompat

        class ReminderWorker(private val context: Context) {
            fun notify(petName: String, days: Int) {
                val notification = NotificationCompat.Builder(context, "reminders")
                    .setContentTitle("$petName's cover ends soon")
                    .setContentText("Renew in the next $days days to keep $petName covered.")
                    .setSmallIcon(R.drawable.ic_paw)
                    .build()
                NotificationManagerCompat.from(context).notify(1, notification)
            }
        }

        """#

    private static let englishResourcesText = #"""
        <?xml version="1.0" encoding="utf-8"?>
        <resources xmlns:xliff="urn:oasis:names:tc:xliff:document:1.2">
            <string name="app_name">PetCover</string>
            <string name="renew_title">Time to renew</string>
            <string name="renew_reminder">Your cover for <xliff:g id="pet" example="Biscuit">%1$s</xliff:g> ends soon.</string>
            <string name="renew_button">Renew now</string>
            <string name="quote_button">Get a quote</string>
            <string name="terms_intro">Read the \"Cover terms\" before you renew.\nThey explain what\'s included.</string>
            <string name="welcome">"  Welcome back!  "</string>
            <string name="plan_highlight">Includes <b>vet visits</b> and dental care</string>
            <plurals name="pets_covered">
                <item quantity="one">%d pet covered</item>
                <item quantity="other">%d pets covered</item>
            </plurals>
            <string-array name="plan_names">
                <item>Basic</item>
                <item>Plus</item>
                <item>Premium</item>
            </string-array>
        </resources>

        """#

    private static let germanResourcesText = #"""
        <?xml version="1.0" encoding="utf-8"?>
        <resources xmlns:xliff="urn:oasis:names:tc:xliff:document:1.2">
            <string name="renew_title">Zeit zum Verlängern</string>
            <string name="renew_reminder">Ihr Schutz für <xliff:g id="pet" example="Biscuit">%1$s</xliff:g> endet bald.</string>
            <string name="renew_button">Verlängern</string>
            <string name="quote_button">Angebot anfordern</string>
            <string name="terms_intro">Lesen Sie die \"Versicherungsbedingungen\", bevor Sie verlängern.\nSie erklären, was enthalten ist.</string>
            <string name="welcome">"  Willkommen zurück!  "</string>
            <string name="plan_highlight">Mit <b>Tierarztbesuchen</b> und Zahnpflege</string>
            <plurals name="pets_covered">
                <item quantity="one">%d Tier versichert</item>
                <item quantity="other">%d Tiere versichert</item>
            </plurals>
            <string-array name="plan_names">
                <item>Basis</item>
                <item>Plus</item>
                <item>Premium</item>
            </string-array>
        </resources>

        """#

    private static let colors = """
        <?xml version="1.0" encoding="utf-8"?>
        <resources>
            <color name="brand">#FF2E7D32</color>
            <color name="background">#FFFFFFFF</color>
        </resources>

        """

    private static let pricingText = #"""
        import { useState } from "react";
        import { fetchQuote } from "./api";
        import "./pricing.css";

        type Plan = "basic" | "plus" | "premium";

        const first = <T,>(items: T[]): T | undefined => items[0];

        export function Pricing({ count, plans }: { count: number; plans: Plan[] }) {
          const [plan, setPlan] = useState<Plan>(first(plans) ?? "basic");

          return (
            <section className="pricing flex items-center">
              <h1>Cover for every pet</h1>
              <img src="/images/dog.png" alt="A happy dog in the park" />
              <p>{count} pets covered</p>
              <p>Hello <b>there</b>, welcome</p>
              <p>
                Pick a plan <PlanPicker value={plan} onChange={setPlan} /> for cats &amp; dogs.
              </p>
              <button className="btn btn-primary" onClick={() => fetchQuote(plan)} aria-label="Get a quote for your pet">
                Get a quote
              </button>
            </section>
          );
        }

        """#

    private static let apiText = #"""
        import { round } from "./money";

        export type Quote = { plan: string; monthly: number; status: "paid" | "due" };

        const base = `${location.origin}/api`;
        const pricePattern = /"price":\s*(\d+)/;

        export async function fetchQuote(plan: string): Promise<Quote> {
          const response = await fetch("/api/quote", { method: "POST", body: JSON.stringify({ plan }) });
          if (!response.ok) {
            console.error("Quote request failed", response.status);
            throw new Error("We couldn't get a price right now. Please try again.");
          }
          return parse<Quote>(await response.json());
        }

        export function monthlyPrice(yearly: number, months: number): number {
          const monthly = round(yearly) / months;
          return round(monthly);
        }

        export function isPaid(quote: Quote): boolean {
          return quote.status === "paid";
        }

        export const headers = { "Content-Type": "application/json", Accept: "application/json" };

        export const labels = { plan: "Your plan", monthly: "Per month" };

        function parse<T>(value: unknown): T {
          return value as T;
        }

        """#

    private static let webRemindersText = #"""
        const { formatDate } = require("./dates");

        const css = String.raw;
        const styles = css`
          .reminder { padding: 8px; }
        `;

        function remind(pet, renewsOn) {
          const el = document.getElementById("reminder");
          el.className = "reminder visible";
          if (localStorage.getItem("reminder-dismissed")) return;
          alert(`${pet.name}'s cover ends on ${formatDate(renewsOn)}. Renew now to stay covered.`);
        }

        function confirmCancel() {
          return confirm("Cancel your pet's cover? You can rejoin at any time.");
        }

        module.exports = { remind, confirmCancel, styles };

        """#

    private static let serverRemindersText = #"""
        """Renewal reminder emails for PetCover customers."""

        import logging

        from .mail import send, _

        logger = logging.getLogger(__name__)

        SUBJECT = "Your pet's cover is ending soon"
        TEMPLATES = r"templates\emails"
        SIGNATURE = b"PetCover Ltd"


        def send_reminder(customer, payload):
            """Send the renewal reminder to one customer."""
            if payload["plan"] == "basic":
                return
            status = payload["status"]
            if status == "active":
                body = f"""Hi {customer.name},

        Your cover for {customer.pet} ends on {customer.renews_on}. Renew today to keep it as it is.
        Your reference is {{{customer.reference}}}.

        The PetCover team"""
                send(customer.email, SUBJECT, body)
                logger.info("Sent a reminder to %s", customer.email)
            print(_("Reminder sent"))

        """#

    private static let pricesText = """
        from decimal import Decimal, ROUND_HALF_UP


        def monthly_price(yearly, months):
            if months <= 0:
                raise ValueError("A plan needs at least one month.")
            monthly = round_price(Decimal(yearly)) / months
            return round_price(monthly)


        def round_price(value):
            return value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)

        """

    private static let readme = """
        # PetCover

        The PetCover app for iOS, Android and the web, and the server that sends its renewal reminders.

        """
}
