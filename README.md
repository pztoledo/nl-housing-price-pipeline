# Automated Dutch Housing Price Pipeline

An automated pipeline that checks Statistics Netherlands (CBS) for new house price data, loads only the new months into MySQL, emails the latest figures, and feeds a Power BI dashboard. A second workflow emails me if the pipeline fails.

**Tools:** n8n · CBS open data API · MySQL · Power BI Desktop

![Dashboard](images/dashboard.png)

## Summary

Dutch house prices are still rising, but more slowly. In October 2026 the CBS price index for existing homes stood at 156.7 (2020 = 100): 0.5% above September and 2.9% above a year earlier. Year-on-year growth was 11.5% in January 2025 and has slowed in almost every month since. Over the longer run, the index in October 2026 is about twice the 2010 level (77.5), with price drops in 2009-2013 and again in 2023.

I built the pipeline so that an analyst does not have to open CBS StatLine by hand every month. n8n checks for a new month, loads it, and sends an email with the key figures. The dashboard shows what changed.

## Business question

A housing-market analyst at a bank or municipality wants to know, as soon as CBS publishes a new month, how Dutch house prices moved and whether the move is unusual, without opening StatLine by hand.

### Questions this project answers

1. How have house prices changed over the last 15 years?
2. How much did prices rise or fall in the latest month, and compared with a year ago?
3. Is the latest monthly move unusual compared with recent months? *(not built yet, see Next steps)*

### KPIs

| KPI | Meaning | Calculation |
|---|---|---|
| Latest price index | Price level of existing homes, 2020 = 100 | CBS table 85773ENG |
| MoM % | Change compared with the previous month | index / index 1 month earlier - 1 |
| YoY % | Change compared with the same month a year earlier | index / index 12 months earlier - 1 |

### Key terms

- **Price index:** follows how the prices of existing homes sold in the Netherlands change over time. It is set to 100 in 2020, so 156.7 means prices are about 57% above the 2020 average.
- **MoM / YoY:** a comparison with the previous month / the same month a year earlier. They describe the past; they are not forecasts.
- **Average purchase price:** what homes sold for on average. CBS says it does not show price development, because the mix of homes sold changes every month. The dashboard uses the index for trends and shows the average price for context only.

## Architecture

```mermaid
flowchart LR
  A["CBS StatLine API<br/>table 85773ENG"] --> B["n8n workflow<br/>(runs locally)"]
  B --> C[("MySQL<br/>housing_price_index")]
  C --> D["SQL view<br/>kpi_housing"]
  D --> E["Power BI Desktop<br/>(manual refresh)"]
  D --> F["Email alert<br/>(SMTP, latest month)"]
  B -->|on failure| H["Error workflow<br/>(failure email)"]
  B -.-> G["Power BI Service refresh<br/>(not implemented, needs paid licence)"]
```

Solid lines are implemented. The dashed line is not.

![n8n workflow](images/workflow.png)

### How the n8n workflow works

| Step | Node | What it does |
|---|---|---|
| 1 | Schedule Trigger | Starts the workflow on a schedule |
| 2 | SQL query - Latest date | Finds the latest period already stored |
| 3 | HTTP Request | Asks the CBS API only for periods newer than that (`$filter` query parameter, retries on failure) |
| 4 | If - New row added | Checks whether new rows came back. If not, the workflow stops (No Operation) |
| 5 | Split Out | Turns the API's list of rows into one item per month |
| 6 | Edit Fields | Keeps the needed columns, renames them and builds a real date from the CBS period code |
| 7 | Filter | Keeps monthly rows only (CBS also returns quarterly and yearly rows) |
| 8 | Insert or update rows | Upserts on `period_code`, so re-running never creates duplicates |
| 9 | Execute a SQL query | Reads the latest month from `kpi_housing` (`ORDER BY period_start DESC LIMIT 1`, Execute Once) |
| 10 | Send an Email | Sends one email with the month, price index, MoM %, YoY % and a reminder to update the dashboard (SMTP, Execute Once) |
| 11 | Refresh a dataset (deactivated) | Power BI node, see Limitations |

### Error handling

The main workflow has a second workflow set as its **Error Workflow** in the workflow settings. If any node fails (for example the API is down or the database is unreachable), n8n starts that workflow, which sends me an email through SMTP. The HTTP Request node also retries on failure before giving up, because public APIs sometimes time out.

The error workflow is exported separately as `error-workflow.json`.

### Design decisions

- **Incremental load:** CBS publishes about one new month per month, so the workflow checks what is stored and fetches only newer data.
- **Upsert on `period_code`:** pipelines get re-run, and the primary key makes that safe.
- **Monthly rows only:** the table mixes months, quarters and years. Mixing them would break the MoM and YoY calculations.
- **Price index instead of average price** for the trend, for the reason given in Key terms.
- **MoM and YoY calculated in SQL** (window functions) instead of copied from CBS, so the method is transparent.
- **One email per run:** the email query returns only the latest month (`LIMIT 1`) and both email nodes use Execute Once, so one email is sent however many months were loaded.
- **Separate error workflow:** failures are reported by email instead of going unnoticed in the execution list.
- **n8n runs locally:** n8n Cloud cannot reach a MySQL database on a personal computer, and the self-hosted Community edition is free with no trial limit.

## Data source

- **Table:** CBS "Existing own homes; purchase prices, price indices 2020=100" (85773ENG)
- **API:** `https://opendata.cbs.nl/ODataApi/OData/85773ENG/TypedDataSet`
- **Coverage:** monthly from January 1995, new figures about 22 days after each month
- **Columns used:** `Periods` (e.g. `1995MM01`), `PriceIndexSellingPrices_1`, `AveragePurchasePrice_7`, `SoldHomes_4`
- **Licence:** CC BY 4.0. Contains data from Statistics Netherlands (CBS).

## Database

The table and the `kpi_housing` view are in [`sql/schema.sql`](sql/schema.sql). The view calculates MoM and YoY with `LAG` window functions (1 and 12 months back), so the table must have no missing months.

## Dashboard

One page, built in Power BI Desktop from the `kpi_housing` view:

- KPI cards for the latest month (index, MoM %, YoY %)
- A year range slicer with cards that follow the selection
- Year-on-year change by year, price index over time, and average purchase price for context
- A short "how to read this" and "what this means" text for non-technical readers

The dashboard is refreshed manually in Power BI Desktop. A PDF export is in [`Dashboard.pdf`](Dashboard.pdf).

## Email alert

When a new month is loaded, n8n sends a plain-text email:

```
Subject: New CBS housing data: October 2026

Dutch house prices, October 2026

Price index: 156.70 (2020 = 100)
Change vs previous month: 0.45%
Change vs same month last year: 2.89%
Update the Dashboard manually.
Source: CBS StatLine, table 85773ENG
```

If no new month has been published, the workflow stops and no email is sent. I tested this by deleting the latest month, running the workflow (one email), and running it again straight away (no email).

## Validation

The latest figures on the dashboard (156.70, 0.45% MoM, 2.89% YoY) match the CBS published table for October 2026 (156.7, 0.5%, 2.9%). The small differences come from rounding (see Limitations).

## Problems I ran into

1. **n8n Cloud could not reach my local database.** I started on the Cloud trial and then switched to a local install, so n8n and MySQL can talk to each other.
2. **The database required a date that n8n was not sending.** `period_start` was `NOT NULL`, but the API only has a text code like `1995MM01`. I built the date inside the Edit Fields node.
3. **The API returned quarterly and yearly rows as well as months.** They would have broken the `LAG` calculations, so I added a Filter node that keeps rows containing `MM`.
4. **A delete statement did not do what I expected.** `WHERE period_code = 'a' OR 'b'` only tested the first value. I rewrote it with `IN (...)` to remove test rows.
5. **The KPI cards showed meaningless totals.** Cards add up every row. I restricted them to the latest month.
6. **The API filter was not applied at first.** The filter text was not set up as a real query parameter, so the workflow could download the full history on every run. I added `$filter` as a query parameter and checked that only the new months came back.
7. **I received hundreds of emails.** Send Email sends one message per item, and my email query had no `LIMIT`, so it returned every month. I changed the query to return only the latest month and switched on Execute Once. The flood also caused a temporary Gmail login block, so I waited before testing again.

## Limitations

- MoM and YoY are calculated from index values published with one decimal, so they can differ slightly from CBS's own percentages (October 2026: 0.45% here, 0.5% at CBS).
- The yearly bars are averages of monthly values, so they do not exactly match CBS's annual figures, and the current year is incomplete.
- n8n runs on my computer, so scheduled runs, emails and failure alerts only happen while it is running.
- The email reports only the latest month, even if several months were loaded in one run.
- The dashboard is refreshed by hand. Automatic refresh needs the Power BI Service (paid licence) and a gateway, so the Power BI node in the workflow is deactivated.

## Next steps

- A check for whether the latest monthly change is unusual compared with the previous 12 months, added to the email
- A second page comparing municipalities (CBS table 83625ENG)
- DAX measures once I have practised them

## How to run it

1. Install n8n locally (Community edition) and MySQL.
2. Create a database and run [`sql/schema.sql`](sql/schema.sql).
3. In n8n, import `error-workflow.json` first, then `workflow.json`. Add your own MySQL and SMTP credentials (for Gmail, use an app password).
4. Replace the example email addresses in both email nodes with your own.
5. In the settings of the main workflow, choose the imported error workflow as the **Error Workflow**.
6. Run the main workflow manually once to load the full history.
7. Open Power BI Desktop, connect to your database and the `kpi_housing` view, and click Refresh.

The exported workflows have credentials and personal email addresses removed.

## Repository contents

```
README.md
workflow.json          main n8n workflow
error-workflow.json    n8n error workflow (failure email)
sql/schema.sql         table and kpi_housing view
Dashboard.pdf          dashboard export
images/                screenshots used in this README
```

## How I used AI

I used Claude (Anthropic's AI assistant) as a learning and debugging aid while building this project. I want to be clear about what that meant.

**What I used it for**
- Scoping: discussing which project would fit the roles I am applying for, and choosing the data source.
- Learning: a step-by-step plan, and explanations of things I had not used before, such as the CBS OData API, n8n nodes and upserts.
- Debugging: sharing screenshots, my exported workflow and error messages, and asking why something failed.
- Review: feedback on my dashboard and help drafting the dashboard text, which I then edited.

**What I did myself**
- Built the workflows and database, and chose which fields to keep.
- Decided to run n8n locally after finding that Cloud could not reach my database.
- Designed the dashboard and its charts.
- Added the error workflow.
- Checked the results against the published CBS table.
- Tested the pipeline by deleting rows and re-running it.

**How I check the output.** I do not paste in answers I cannot explain. I read the API documentation and the column descriptions myself, ran queries to check the data, and compared the dashboard with CBS. Where the assistant's advice was wrong or incomplete, I corrected it.

I can walk through any node, query or chart in this project.
