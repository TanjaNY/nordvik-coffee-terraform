# Nordvik Coffee – Datenbankzugang für Studierende

Ihr bekommt von eurer Trainerin einen Benutzernamen (`student_<name>`) und ein Passwort.
Ein AWS-Konto braucht ihr nicht.

## Verbindungsdaten

| Feld      | Wert                                   |
|-----------|----------------------------------------|
| Host      | bekommt ihr von eurer Trainerin        |
| Port      | `5432`                                 |
| Datenbank | `nordvik_coffee`                       |
| Benutzer  | `student_<name>`                       |
| SSL       | **erforderlich** (`sslmode=require`)   |

⏰ Die Datenbank läuft nur zu festen Zeiten (siehe Ansage). Außerhalb davon schlägt die Verbindung fehl.

## Verbinden

**psql**
```bash
psql "host=<HOST> port=5432 dbname=nordvik_coffee user=student_<name> sslmode=require"
```

**DBeaver / pgAdmin**
PostgreSQL-Verbindung anlegen, die Werte von oben eintragen und unter *SSL* den Modus `require` wählen.

## Was ihr dürft

- **Lesen** der Demo-Tabellen im Schema `public`: `customers`, `audit_logs`, View `gdpr_audit_summary`
- **Alles** in eurem eigenen Schema `student_<name>` (ist euer Standard-Schema):
  ```sql
  CREATE TABLE my_customers AS SELECT * FROM public.customers;
  UPDATE my_customers SET city = 'Berlin' WHERE city IS NULL;
  ```
- Limits: max. 3 gleichzeitige Verbindungen, Abfragen brechen nach 30 Sekunden ab.

Änderungen an `public` sind nicht möglich. So bleibt die Website funktionsfähig.
