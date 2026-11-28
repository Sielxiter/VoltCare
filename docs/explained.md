# VoltCare — Les parties du projet et leurs technologies

## 1. 🔌 Les bornes (simulées)
- **Rôle** : faire semblant d'être 20 bornes qui envoient leurs données.
- **Techno** : Python + bibliothèque `ocpp` (le "langage" officiel des bornes).
- **Comment** : un script envoie toutes les X secondes un message JSON, par ex. `{borne: 7, temp: 45, statut: "En charge"}`.

## 2. 📮 Le facteur : le broker MQTT
- **Rôle** : recevoir les messages des bornes et les distribuer.
- **Techno** : Mosquitto.
- **Comment** : l'installer (ou le lancer avec Docker). Les bornes **publient** sur un *topic* (ex. `bornes/7`), le livreur **s'abonne** à ce topic.

## 3. 🚚 Le livreur : la passerelle
- **Rôle** : prendre les messages de MQTT et les envoyer à Salesforce.
- **Techno** : Node-RED (visuel, on relie des blocs) ou un script Python.
- **Comment** : bloc *MQTT in* → bloc de transformation → bloc *HTTP request* vers l'API Salesforce (connexion OAuth 2.0).

## 4. 🗂️ Le cerveau : Salesforce
- **Rôle** : stocker les données, décider et automatiser.
- **Techno** :
  - **Developer Edition** : l'org gratuite.
  - **Objets** (tables) : Station, Borne, Session, Mesure, et Case pour les tickets.
  - **Platform Events** : la "boîte aux lettres" qui reçoit les messages.
  - **Apex** : le code (proche de Java).
  - **Flow** : automatisation sans code (ex. "si score > 70 → créer un ticket").
  - **LWC** : composants d'interface (JavaScript).
- **Comment** : presque tout se fait en cliquant dans **Setup** ; le code s'écrit avec **VS Code + Salesforce CLI**.

## 5. 🔮 La voyante : l'API IA
- **Rôle** : donner un score de risque de panne (0 à 100).
- **Techno** : Python, pandas, scikit-learn, FastAPI. Hébergement sur Render ou en local avec ngrok.
- **Comment** : entraîner un modèle sur les données du simulateur, l'exposer avec une route `POST /predict`. Salesforce l'appelle en Apex (Queueable).

## 6. 📱 Le messager : Telegram
- **Rôle** : prévenir le technicien.
- **Techno** : bot Telegram (créé avec @BotFather).
- **Comment** : Salesforce envoie une requête HTTP à l'API du bot. Le jeton est stocké dans une **Named Credential** (jamais dans le code).

## 7. 🗺️ Les écrans
- **Tableau de bord** (pour le responsable) : Reports & Dashboards de Salesforce, sans code.
- **Portail client** : **Experience Cloud** + carte **Leaflet / OpenStreetMap** dans un composant LWC.

## 🧰 Outils autour du projet
- **Postman** : tester les API.
- **Git + GitHub** : versionner le code.
- **Trello** : organiser les tâches.
- **draw.io** : faire les diagrammes.

---
**👉 Prochaine étape (semaine 1)** : créer l'org **Salesforce Developer Edition** et découvrir l'interface.