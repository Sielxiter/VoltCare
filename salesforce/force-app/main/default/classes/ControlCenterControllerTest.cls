@IsTest
private class ControlCenterControllerTest {
    private class HealthMock implements HttpCalloutMock {
        private final Integer statusCode;
        HealthMock(Integer statusCode) {
            this.statusCode = statusCode;
        }
        public HttpResponse respond(HttpRequest request) {
            System.assert(request.getEndpoint().endsWith('/health'));
            HttpResponse response = new HttpResponse();
            response.setStatusCode(statusCode);
            response.setBody('{"status":"ok"}');
            return response;
        }
    }

    @IsTest
    static void statusWithoutControlRecordShowsTheDefaults() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        insert as system new Case(Subject = 'Fault', Status = 'New', Borne__c = borne.Id);

        ControlCenterController.Status status = ControlCenterController.getStatus();

        System.assertEquals(true, status.running);
        System.assertEquals(10, status.intervalSeconds);
        System.assertEquals(1, status.openCases);
        System.assertEquals(1, status.points.size());
        System.assertEquals(1, status.points[0].openCases);
        System.assertEquals('Disponible', status.points[0].status);
    }

    @IsTest
    static void statusShowsTheScoreThatOpenedAPreventiveCase() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        insert as system new Case(Subject = 'Fault', Status = 'New', Borne__c = borne.Id);
        Case preventive = new Case(Subject = 'High failure risk', Status = 'New', Borne__c = borne.Id, Risk_Score__c = 91.19);
        insert as system preventive;

        ControlCenterController.Point point = ControlCenterController.getStatus().points[0];

        System.assertEquals(2, point.openCases);
        System.assertEquals(preventive.Id, point.riskCaseId);
        System.assertEquals(91.19, point.riskCaseScore);
        System.assertNotEquals(null, point.riskCaseNumber);
    }

    @IsTest
    static void noPreventiveCaseLeavesTheTriggerEmpty() {
        VoltCareTestData.chargingPoint('Disponible');
        System.assertEquals(null, ControlCenterController.getStatus().points[0].riskCaseScore);
    }

    @IsTest
    static void pauseAndSpeedAreSavedOnOneControlRecord() {
        ControlCenterController.setRunning(false);
        ControlCenterController.setInterval(30);

        List<Simulator_Control__c> controls = [
            SELECT Name, Running__c, Interval_Seconds__c FROM Simulator_Control__c WITH SYSTEM_MODE
        ];
        System.assertEquals(1, controls.size());
        System.assertEquals(ControlCenterController.CONTROL_NAME, controls[0].Name);
        System.assertEquals(false, controls[0].Running__c);
        System.assertEquals(30, controls[0].Interval_Seconds__c);
        System.assertEquals(false, ControlCenterController.getStatus().running);
    }

    @IsTest
    static void intervalOutsideTheLimitsIsRefused() {
        try {
            ControlCenterController.setInterval(1);
            System.assert(false, 'An interval of 1 second should be refused');
        } catch (AuraHandledException e) {
            System.assertEquals(0, [SELECT COUNT() FROM Simulator_Control__c WITH SYSTEM_MODE]);
        }
    }

    @IsTest
    static void commandIsStoredForTheSimulator() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');

        ControlCenterController.sendCommand(borne.Id, 'FAULT');

        Borne__c saved = [SELECT Demo_Command__c, Demo_Command_At__c FROM Borne__c WHERE Id = :borne.Id WITH SYSTEM_MODE];
        System.assertEquals('FAULT', saved.Demo_Command__c);
        System.assertNotEquals(null, saved.Demo_Command_At__c);
    }

    @IsTest
    static void unknownCommandIsRefused() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        try {
            ControlCenterController.sendCommand(borne.Id, 'EXPLODE');
            System.assert(false, 'An unknown command should be refused');
        } catch (AuraHandledException e) {
            System.assertEquals(null, [SELECT Demo_Command__c FROM Borne__c WHERE Id = :borne.Id WITH SYSTEM_MODE].Demo_Command__c);
        }
    }

    @IsTest
    static void repairClosesCasesAndServicesThePoint() {
        Borne__c borne = VoltCareTestData.chargingPoint('Hors service');
        insert as system new Case(Subject = 'Fault', Status = 'New', Borne__c = borne.Id);

        ControlCenterController.repair(borne.Id);

        Borne__c saved = [SELECT Status__c, Last_Maintenance__c FROM Borne__c WHERE Id = :borne.Id WITH SYSTEM_MODE];
        System.assertEquals('Disponible', saved.Status__c);
        System.assertNotEquals(null, saved.Last_Maintenance__c);
        System.assertEquals(0, [SELECT COUNT() FROM Case WHERE Borne__c = :borne.Id AND IsClosed = false WITH SYSTEM_MODE]);
    }

    @IsTest
    static void resetDemoStartsFromACleanState() {
        Borne__c borne = VoltCareTestData.chargingPoint('Hors service');
        update as system new Borne__c(Id = borne.Id, Risk_Score__c = 55, Risk_Score_History__c = '2026-12-31T12:00:00Z;55.0');
        insert as system new Case(Subject = 'Fault', Status = 'New', Borne__c = borne.Id);
        Contact client = new Contact(LastName = 'Client', External_Id__c = 'TEST-C-' + VoltCareTestData.uniqueKey());
        insert as system client;
        insert as system new Session_Recharge__c(
            External_Id__c = 'TEST-S-' + VoltCareTestData.uniqueKey(),
            Borne__c = borne.Id,
            Client__c = client.Id,
            Start_Time__c = System.now(),
            Status__c = 'En cours'
        );

        System.assertEquals(1, ControlCenterController.resetDemo());

        Borne__c saved = [
            SELECT Status__c, Risk_Score__c, Risk_Score_History__c, Last_Maintenance__c
            FROM Borne__c WHERE Id = :borne.Id WITH SYSTEM_MODE
        ];
        System.assertEquals('Disponible', saved.Status__c);
        System.assertEquals(null, saved.Risk_Score__c);
        System.assertEquals(null, saved.Risk_Score_History__c);
        System.assertNotEquals(null, saved.Last_Maintenance__c);
        System.assertEquals(0, [SELECT COUNT() FROM Session_Recharge__c WHERE Status__c = 'En cours' WITH SYSTEM_MODE]);
        System.assertEquals(0, [SELECT COUNT() FROM Case WHERE IsClosed = false WITH SYSTEM_MODE]);
    }

    @IsTest
    static void aiHealthCheckReportsTheService() {
        Test.setMock(HttpCalloutMock.class, new HealthMock(200));
        System.assertEquals(true, ControlCenterController.checkAi());
        Test.setMock(HttpCalloutMock.class, new HealthMock(503));
        System.assertEquals(false, ControlCenterController.checkAi());
    }
}
