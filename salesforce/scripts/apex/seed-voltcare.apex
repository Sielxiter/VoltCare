/*
 * VoltCare demo-data initializer.
 *
 * Run after deploying the VoltCare metadata:
 *   sf apex run --file scripts/apex/seed-voltcare.apex --target-org VoltCare
 *
 * It is safe to run again. Records with External ID fields are upserted.
 * Portal login Users are intentionally not created here: their licence and profile
 * must be selected by an administrator in Salesforce Setup. The script does create
 * the Contact record used for the future Test Technician portal account.
 */

List<Account> accounts = new List<Account>();
for (Integer accountIndex = 1; accountIndex <= 12; accountIndex++) {
    String suffix = String.valueOf(1000 + accountIndex).substring(1);
    accounts.add(new Account(
        External_Id__c = 'ACC-C' + suffix,
        Name = 'Demo Customer Account ' + suffix
    ));
}
accounts.add(new Account(
    External_Id__c = 'ACC-VOLTCARE-FIELD',
    Name = 'VoltCare Field Operations'
));
upsert accounts External_Id__c;

Map<String, Id> accountIdByExternalId = new Map<String, Id>();
for (Account accountRecord : [
    SELECT Id, External_Id__c
    FROM Account
    WHERE External_Id__c LIKE 'ACC-C%'
    OR External_Id__c = 'ACC-VOLTCARE-FIELD'
]) {
    accountIdByExternalId.put(accountRecord.External_Id__c, accountRecord.Id);
}

List<Contact> clients = new List<Contact>();
for (Integer clientIndex = 1; clientIndex <= 12; clientIndex++) {
    String externalId = 'C' + String.valueOf(1000 + clientIndex).substring(1);
    String suffix = String.valueOf(1000 + clientIndex).substring(1);
    clients.add(new Contact(
        External_Id__c = externalId,
        AccountId = accountIdByExternalId.get('ACC-C' + suffix),
        LastName = 'Demo Client ' + String.valueOf(clientIndex),
        Contact_Type__c = 'Customer',
        Email = 'client' + String.valueOf(clientIndex) + '@voltcare.demo',
        Phone = '+212 600 000 ' + suffix
    ));
}
upsert clients External_Id__c;

Contact technicianContact = new Contact(
    External_Id__c = 'T001',
    AccountId = accountIdByExternalId.get('ACC-VOLTCARE-FIELD'),
    LastName = 'Test Technician',
    Contact_Type__c = 'Technician',
    Sector__c = 'North',
    Email = 'technician.portal@voltcare.demo',
    Phone = '+212 600 000 901'
);
upsert technicianContact External_Id__c;
Id testTechnicianContactId = [
    SELECT Id
    FROM Contact
    WHERE External_Id__c = 'T001'
    LIMIT 1
].Id;

List<String> sectors = new List<String>{'North', 'South', 'East', 'West'};
List<Station__c> stations = new List<Station__c>();
for (Integer index = 0; index < sectors.size(); index++) {
    Integer stationIndex = index + 1;
    stations.add(new Station__c(
        External_Id__c = 'ST' + String.valueOf(1000 + stationIndex).substring(1),
        Name = 'VoltCare ' + sectors[index] + ' Station',
        Routing_Sector__c = sectors[index],
        City__c = 'Demo City ' + String.valueOf(stationIndex),
        Address__c = String.valueOf(stationIndex) + ' VoltCare Avenue'
    ));
}
upsert stations External_Id__c;

Set<String> stationExternalIds = new Set<String>();
for (Station__c station : stations) {
    stationExternalIds.add(station.External_Id__c);
}
Map<String, Id> stationIdByExternalId = new Map<String, Id>();
for (Station__c station : [
    SELECT Id, External_Id__c
    FROM Station__c
    WHERE External_Id__c IN :stationExternalIds
]) {
    stationIdByExternalId.put(station.External_Id__c, station.Id);
}

List<Borne__c> chargingPoints = new List<Borne__c>();
for (Integer chargingPointIndex = 1; chargingPointIndex <= 12; chargingPointIndex++) {
    Integer stationIndex = ((chargingPointIndex - 1) / 3) + 1;
    String borneExternalId = 'B' + String.valueOf(1000 + chargingPointIndex).substring(1);
    chargingPoints.add(new Borne__c(
        External_Id__c = borneExternalId,
        Name = 'Charging Point ' + String.valueOf(1000 + chargingPointIndex).substring(1),
        Station__c = stationIdByExternalId.get('ST' + String.valueOf(1000 + stationIndex).substring(1)),
        Power__c = chargingPointIndex <= 6 ? 22 : 50,
        Status__c = 'Disponible',
        Last_Communication__c = System.now().addMinutes(-chargingPointIndex)
    ));
}
upsert chargingPoints External_Id__c;

Set<String> chargingPointExternalIds = new Set<String>();
for (Borne__c chargingPoint : chargingPoints) {
    chargingPointExternalIds.add(chargingPoint.External_Id__c);
}
Map<String, Id> chargingPointIdByExternalId = new Map<String, Id>();
for (Borne__c chargingPoint : [
    SELECT Id, External_Id__c
    FROM Borne__c
    WHERE External_Id__c IN :chargingPointExternalIds
]) {
    chargingPointIdByExternalId.put(chargingPoint.External_Id__c, chargingPoint.Id);
}

Set<String> clientExternalIds = new Set<String>();
for (Contact client : clients) {
    clientExternalIds.add(client.External_Id__c);
}
Map<String, Id> clientIdByExternalId = new Map<String, Id>();
for (Contact client : [
    SELECT Id, External_Id__c
    FROM Contact
    WHERE External_Id__c IN :clientExternalIds
]) {
    clientIdByExternalId.put(client.External_Id__c, client.Id);
}

Map<Id, Id> clientIdByChargingPointId = new Map<Id, Id>();
for (Integer chargingPointIndex = 1; chargingPointIndex <= 12; chargingPointIndex++) {
    String suffix = String.valueOf(1000 + chargingPointIndex).substring(1);
    clientIdByChargingPointId.put(
        chargingPointIdByExternalId.get('B' + suffix),
        clientIdByExternalId.get('C' + suffix)
    );
}

Datetime nowTime = System.now();
List<Session_Recharge__c> sessions = new List<Session_Recharge__c>();
List<Mesure_Borne__c> measurements = new List<Mesure_Borne__c>();
for (Integer recordIndex = 1; recordIndex <= 12; recordIndex++) {
    String suffix = String.valueOf(1000 + recordIndex).substring(1);
    String borneExternalId = 'B' + suffix;
    String clientExternalId = 'C' + suffix;
    Datetime startTime = nowTime.addDays(-recordIndex).addHours(-2);
    sessions.add(new Session_Recharge__c(
        External_Id__c = 'SEED-SESSION-' + suffix,
        Borne__c = chargingPointIdByExternalId.get(borneExternalId),
        Client__c = clientIdByExternalId.get(clientExternalId),
        Start_Time__c = startTime,
        End_Time__c = startTime.addMinutes(75),
        Energy__c = 12 + recordIndex,
        Status__c = 'Terminée'
    ));
    measurements.add(new Mesure_Borne__c(
        External_Id__c = 'SEED-MEASUREMENT-' + suffix,
        Borne__c = chargingPointIdByExternalId.get(borneExternalId),
        Timestamp__c = startTime.addMinutes(30),
        Temperature__c = 28 + recordIndex,
        Voltage__c = 230,
        Current__c = recordIndex <= 6 ? 16 : 32,
        Energy__c = 6 + recordIndex
    ));
}
upsert sessions External_Id__c;
upsert measurements External_Id__c;

Set<Id> seededCaseChargingPoints = new Set<Id>{
    chargingPointIdByExternalId.get('B002'),
    chargingPointIdByExternalId.get('B005'),
    chargingPointIdByExternalId.get('B008')
};
List<Group> maintenanceQueues = [
    SELECT Id
    FROM Group
    WHERE Type = 'Queue'
    AND DeveloperName = 'Maintenance_Queue'
    LIMIT 1
];
if (maintenanceQueues.isEmpty()) {
    throw new IllegalArgumentException(
        'Maintenance Queue was not found. Deploy Maintenance_Queue.queue-meta.xml first.'
    );
}
Id maintenanceQueueId = maintenanceQueues[0].Id;

Set<Id> chargingPointsWithSeededCases = new Set<Id>();
List<Case> existingCasesToUpdate = new List<Case>();
for (Case existingCase : [
    SELECT Id, Borne__c
    FROM Case
    WHERE Borne__c IN :seededCaseChargingPoints
    AND Subject = 'Seeded maintenance example'
]) {
    chargingPointsWithSeededCases.add(existingCase.Borne__c);
    existingCasesToUpdate.add(new Case(
        Id = existingCase.Id,
        OwnerId = maintenanceQueueId,
        Assigned_Technician__c = testTechnicianContactId,
        ContactId = clientIdByChargingPointId.get(existingCase.Borne__c)
    ));
}
if (!existingCasesToUpdate.isEmpty()) {
    update existingCasesToUpdate;
}

List<Case> casesToInsert = new List<Case>();
for (Id chargingPointId : seededCaseChargingPoints) {
    if (!chargingPointsWithSeededCases.contains(chargingPointId)) {
        casesToInsert.add(new Case(
            Subject = 'Seeded maintenance example',
            Status = 'New',
            Origin = 'Web',
            Priority = 'Medium',
            Maintenance_Type__c = 'Corrective',
            Borne__c = chargingPointId,
            ContactId = clientIdByChargingPointId.get(chargingPointId),
            Assigned_Technician__c = testTechnicianContactId,
            OwnerId = maintenanceQueueId,
            Description = 'Demo maintenance Case created by seed-voltcare.apex.'
        ));
    }
}
if (!casesToInsert.isEmpty()) {
    insert casesToInsert;
}

System.debug(LoggingLevel.INFO,
    'VoltCare seed completed: 12 clients, 4 stations, 12 charging points, ' +
    '12 completed sessions, 12 measurements, and sample maintenance Cases.'
);
