@IsTest
private class RiskPredictionJobTest {
    private class Mock implements HttpCalloutMock {
        Integer code;
        Decimal score;
        Boolean wrongId = false;
        Integer calls = 0;
        Mock(Integer code, Decimal score) { this.code = code; this.score = score; }
        public HttpResponse respond(HttpRequest request) {
            calls++;
            Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            HttpResponse response = new HttpResponse();
            response.setStatusCode(code);
            response.setBody(JSON.serialize(new Map<String, Object>{
                'request_id' => wrongId ? 'OTHER' : sent.get('request_id'),
                'borne_id' => sent.get('borne_id'),
                'risk_score' => score,
                'model_version' => '1.0'
            }));
            return response;
        }
    }

    @TestSetup
    static void setup() {
        Station__c station = new Station__c(Name = 'Risk Station', External_Id__c = 'ST-RISK', Routing_Sector__c = 'North');
        insert station;
        insert new Borne__c(Name = 'B001', External_Id__c = 'B001', Station__c = station.Id, Status__c = 'En charge');
        insert new Contact(LastName = 'North Technician', Contact_Type__c = 'Technician', Sector__c = 'North');
    }

    private static RiskPredictionJob.Measurement measurement(Datetime at) {
        RiskPredictionJob.Measurement item = new RiskPredictionJob.Measurement();
        item.borneId = 'B001';
        item.temperature = 80;
        item.voltage = 205;
        item.current = 38;
        item.energy = 12;
        item.timestamp = at;
        return item;
    }

    private static void run(Mock mock, Datetime at) {
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.enqueueJob(new RiskPredictionJob(new List<RiskPredictionJob.Measurement>{ measurement(at) }));
        Test.stopTest();
    }

    private static Borne__c borne() {
        return [SELECT Id, Risk_Score__c, Risk_Score_Timestamp__c FROM Borne__c WHERE External_Id__c = 'B001'];
    }

    @IsTest static void highScoreIsStoredAndOpensOnePreventiveCase() {
        Datetime at = Datetime.newInstanceGmt(2026, 12, 21, 10, 0, 0);
        run(new Mock(200, 85.5), at);
        System.assertEquals(85.5, borne().Risk_Score__c);
        System.assertEquals(at, borne().Risk_Score_Timestamp__c);
        Case preventive = [SELECT Maintenance_Type__c, Priority, Risk_Score__c, Assigned_Technician__r.LastName FROM Case WHERE Borne__c = :borne().Id];
        System.assertEquals('Preventive', preventive.Maintenance_Type__c);
        System.assertEquals('High', preventive.Priority);
        System.assertEquals(85.5, preventive.Risk_Score__c);
        System.assertEquals('North Technician', preventive.Assigned_Technician__r.LastName);

        // A further high score while the Case is open must not create a second one.
        update new Borne__c(Id = borne().Id, Risk_Score__c = 40);
        update new Borne__c(Id = borne().Id, Risk_Score__c = 95);
        System.assertEquals(1, [SELECT COUNT() FROM Case WHERE Borne__c = :borne().Id]);
    }

    @IsTest static void scoreOfSeventyIsStoredWithoutCase() {
        run(new Mock(200, 70), System.now());
        System.assertEquals(70, borne().Risk_Score__c);
        System.assertEquals(0, [SELECT COUNT() FROM Case]);
    }

    @IsTest static void olderMeasurementDoesNotOverwriteNewerScore() {
        Datetime newer = Datetime.newInstanceGmt(2026, 12, 21, 12, 0, 0);
        update new Borne__c(Id = borne().Id, Risk_Score__c = 20, Risk_Score_Timestamp__c = newer);
        run(new Mock(200, 90), newer.addHours(-1));
        System.assertEquals(20, borne().Risk_Score__c);
    }

    @IsTest static void mismatchedResponseIsRejectedAndLogged() {
        Mock mock = new Mock(200, 90);
        mock.wrongId = true;
        run(mock, System.now());
        System.assertEquals(null, borne().Risk_Score__c);
        System.assertEquals(1, [SELECT COUNT() FROM Integration_Log__c WHERE Source__c = 'AI Service']);
    }

    @IsTest static void serviceErrorKeepsTheExistingScore() {
        update new Borne__c(Id = borne().Id, Risk_Score__c = 33);
        run(new Mock(503, null), System.now());
        System.assertEquals(33, borne().Risk_Score__c);
        System.assertEquals(1, [SELECT COUNT() FROM Integration_Log__c WHERE Source__c = 'AI Service']);
    }

    @IsTest static void outOfRangeScoreIsInvalid() {
        System.assertEquals(null, RiskPredictionJob.validScore('{"request_id":"R","borne_id":"B","risk_score":101}', 'R', 'B'));
        System.assertEquals(null, RiskPredictionJob.validScore('not json', 'R', 'B'));
        System.assertEquals(42.5, RiskPredictionJob.validScore('{"request_id":"R","borne_id":"B","risk_score":42.5}', 'R', 'B'));
    }

    @IsTest static void onlyCompleteChargingTelemetryIsScoredAndThrottled() {
        Borne__c point = [SELECT Id, External_Id__c, Status__c, Risk_Score_Timestamp__c FROM Borne__c WHERE External_Id__c = 'B001'];
        Map<String, Borne__c> byId = new Map<String, Borne__c>{ 'B001' => point };
        Datetime at = System.now();
        Borne_Telemetry__e idle = new Borne_Telemetry__e(Borne_Id__c = 'B001', Event_Type__c = 'TELEMETRY',
            Temperature__c = 30, Voltage__c = 230, Current__c = 0, Timestamp__c = at);
        RiskPredictionJob.enqueueFor(new List<Borne_Telemetry__e>{ idle }, byId);
        System.assertEquals(0, Limits.getQueueableJobs(), 'Idle telemetry has no energy and must not be scored');

        point.Risk_Score_Timestamp__c = at.addSeconds(-30);
        Borne_Telemetry__e charging = idle.clone();
        charging.Energy__c = 5;
        RiskPredictionJob.enqueueFor(new List<Borne_Telemetry__e>{ charging }, byId);
        System.assertEquals(0, Limits.getQueueableJobs(), 'A point scored 30 seconds ago must wait');

        point.Risk_Score_Timestamp__c = at.addMinutes(-2);
        RiskPredictionJob.enqueueFor(new List<Borne_Telemetry__e>{ charging }, byId);
        System.assertEquals(1, Limits.getQueueableJobs());
    }

    @IsTest static void pointWithAnOpenCaseIsNotScored() {
        Borne__c point = [SELECT Id, External_Id__c, Status__c, Risk_Score_Timestamp__c FROM Borne__c WHERE External_Id__c = 'B001'];
        Map<String, Borne__c> byId = new Map<String, Borne__c>{ 'B001' => point };
        Borne_Telemetry__e charging = new Borne_Telemetry__e(Borne_Id__c = 'B001', Event_Type__c = 'TELEMETRY',
            Temperature__c = 30, Voltage__c = 230, Current__c = 16, Energy__c = 5, Timestamp__c = System.now());
        Case preventive = new Case(Subject = 'High failure risk', Status = 'New', Borne__c = point.Id);
        insert preventive;

        RiskPredictionJob.enqueueFor(new List<Borne_Telemetry__e>{ charging }, byId);
        System.assertEquals(0, Limits.getQueueableJobs(), 'No prediction while a Case is open');

        preventive.Status = 'Closed';
        update preventive;
        RiskPredictionJob.enqueueFor(new List<Borne_Telemetry__e>{ charging }, byId);
        System.assertEquals(1, Limits.getQueueableJobs(), 'Predictions resume once the Case is closed');
    }

    @IsTest static void outOfServicePointIsNotScored() {
        Borne__c point = [SELECT Id, External_Id__c, Risk_Score_Timestamp__c FROM Borne__c WHERE External_Id__c = 'B001'];
        point.Status__c = 'Hors service';
        Borne_Telemetry__e charging = new Borne_Telemetry__e(Borne_Id__c = 'B001', Event_Type__c = 'TELEMETRY',
            Temperature__c = 30, Voltage__c = 230, Current__c = 16, Energy__c = 5, Timestamp__c = System.now());

        RiskPredictionJob.enqueueFor(new List<Borne_Telemetry__e>{ charging }, new Map<String, Borne__c>{ 'B001' => point });
        System.assertEquals(0, Limits.getQueueableJobs());
    }

    @IsTest static void scoresAreKeptAsAHistory() {
        Datetime at = Datetime.newInstanceGmt(2026, 12, 30, 9, 15, 0);
        run(new Mock(200, 12.34), at);
        System.assertEquals('2026-12-30T09:15:00Z;12.3',
            [SELECT Risk_Score_History__c FROM Borne__c WHERE External_Id__c = 'B001'].Risk_Score_History__c);
    }

    @IsTest static void historyKeepsOnlyTheLatestScores() {
        String history = null;
        Datetime start = Datetime.newInstanceGmt(2026, 12, 30, 9, 0, 0);
        for (Integer i = 0; i < RiskPredictionJob.HISTORY_LENGTH + 5; i++) {
            history = RiskPredictionJob.appendHistory(history, start.addMinutes(i), i);
        }
        List<String> lines = history.split('\n');
        System.assertEquals(RiskPredictionJob.HISTORY_LENGTH, lines.size());
        System.assert(lines[0].startsWith('2026-12-30T09:05:00Z;'), 'The oldest scores are dropped first');
        System.assert(lines[lines.size() - 1].endsWith(';' + (RiskPredictionJob.HISTORY_LENGTH + 4) + '.0'));
    }
}
