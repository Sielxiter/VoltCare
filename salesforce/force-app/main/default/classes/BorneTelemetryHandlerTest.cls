@IsTest
private class BorneTelemetryHandlerTest {
    @TestSetup
    static void createTestData() {
        Station__c station = new Station__c(
            Name = 'Test Station',
            External_Id__c = 'ST-TEST'
        );
        insert station;

        Database.SaveResult borneInsert = Database.insert(new Borne__c(
            Name = 'B001',
            External_Id__c = 'B001',
            Station__c = station.Id
        ), false);
        if (!borneInsert.isSuccess()) {
            System.assert(
                false,
                String.valueOf(borneInsert.getErrors()[0].getStatusCode()) + ': ' +
                borneInsert.getErrors()[0].getMessage()
            );
        }

        insert new Contact(
            LastName = 'Test Client',
            External_Id__c = 'CLIENT-001'
        );
    }

    @IsTest
    static void telemetryCreatesMeasurementAndDeduplicates() {
        Test.startTest();
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-telemetry-001',
            Borne_Id__c = 'B001',
            Event_Type__c = 'TELEMETRY',
            Status__c = 'En charge',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 10, 0, 0),
            Temperature__c = 42,
            Voltage__c = 230,
            Current__c = 16,
            Energy__c = 3.5
        ));
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-telemetry-001',
            Borne_Id__c = 'B001',
            Event_Type__c = 'TELEMETRY',
            Status__c = 'En charge',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 10, 1, 0),
            Temperature__c = 42,
            Voltage__c = 230,
            Current__c = 16
        ));
        Test.stopTest();

        System.assertEquals(1, [SELECT Count() FROM Mesure_Borne__c]);
        System.assertEquals(1, [SELECT Count() FROM Processed_Event__c]);
    }

    @IsTest
    static void sessionLifecycleUpdatesRecords() {
        Test.startTest();
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-session-start-001',
            Borne_Id__c = 'B001',
            Event_Type__c = 'SESSION_STARTED',
            Status__c = 'En charge',
            Session_Id__c = 'SESSION-001',
            Client_Id__c = 'CLIENT-001',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 11, 0, 0)
        ));
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-session-end-001',
            Borne_Id__c = 'B001',
            Event_Type__c = 'SESSION_ENDED',
            Status__c = 'Disponible',
            Session_Id__c = 'SESSION-001',
            Energy__c = 12.5,
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 12, 0, 0)
        ));
        Test.stopTest();

        Session_Recharge__c ended = [
            SELECT Status__c, Energy__c, End_Time__c
            FROM Session_Recharge__c
            WHERE External_Id__c = 'SESSION-001'
        ];
        Borne__c borne = [SELECT Status__c FROM Borne__c WHERE External_Id__c = 'B001'];
        System.assertEquals('Terminée', ended.Status__c);
        System.assertEquals(12.5, ended.Energy__c);
        System.assertEquals('Disponible', borne.Status__c);
    }

    @IsTest
    static void faultInterruptsAnOpenSession() {
        Borne__c borne = [SELECT Id FROM Borne__c WHERE External_Id__c = 'B001'];
        Contact client = [SELECT Id FROM Contact WHERE External_Id__c = 'CLIENT-001'];
        insert new Session_Recharge__c(
            External_Id__c = 'SESSION-FAULT-001',
            Borne__c = borne.Id,
            Client__c = client.Id,
            Start_Time__c = Datetime.newInstanceGMT(2026, 12, 1, 13, 0, 0),
            Status__c = 'En cours'
        );

        Test.startTest();
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-fault-001',
            Borne_Id__c = 'B001',
            Event_Type__c = 'FAULT',
            Status__c = 'Hors service',
            Session_Id__c = 'SESSION-FAULT-001',
            Error_Code__c = 'OVERHEAT',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 13, 30, 0)
        ));
        Test.stopTest();

        Session_Recharge__c session = [
            SELECT Status__c
            FROM Session_Recharge__c
            WHERE External_Id__c = 'SESSION-FAULT-001'
        ];
        Borne__c updatedBorne = [SELECT Status__c FROM Borne__c WHERE Id = :borne.Id];
        System.assertEquals('Interrompue', session.Status__c);
        System.assertEquals('Hors service', updatedBorne.Status__c);
    }

    @IsTest
    static void activeSessionBlocksSecondSessionAndAvailableStatus() {
        Borne__c borne = [SELECT Id FROM Borne__c WHERE External_Id__c = 'B001'];
        Contact client = [SELECT Id FROM Contact WHERE External_Id__c = 'CLIENT-001'];
        borne.Status__c = 'En charge';
        update borne;
        insert new Session_Recharge__c(
            External_Id__c = 'PORTAL-SESSION-001',
            Borne__c = borne.Id,
            Client__c = client.Id,
            Start_Time__c = Datetime.newInstanceGMT(2026, 12, 1, 14, 0, 0),
            Status__c = 'En cours'
        );

        Test.startTest();
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-second-start-001',
            Borne_Id__c = 'B001',
            Event_Type__c = 'SESSION_STARTED',
            Status__c = 'En charge',
            Session_Id__c = 'SIMULATED-SESSION-001',
            Client_Id__c = 'CLIENT-001',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 14, 5, 0)
        ));
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-available-001',
            Borne_Id__c = 'B001',
            Event_Type__c = 'STATUS_CHANGED',
            Status__c = 'Disponible',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 14, 10, 0)
        ));
        Test.stopTest();

        System.assertEquals(1, [SELECT Count() FROM Session_Recharge__c]);
        System.assertEquals('En charge', [SELECT Status__c FROM Borne__c WHERE Id = :borne.Id].Status__c);
        System.assertEquals(2, [SELECT Count() FROM Processed_Event__c]);
    }

    @IsTest
    static void lateReadingDoesNotChangeAClosedSession() {
        Borne__c borne = [SELECT Id FROM Borne__c WHERE External_Id__c = 'B001'];
        Contact client = [SELECT Id FROM Contact WHERE External_Id__c = 'CLIENT-001'];
        insert new Session_Recharge__c(
            External_Id__c = 'PORTAL-STOPPED', Borne__c = borne.Id, Client__c = client.Id,
            Start_Time__c = Datetime.newInstanceGMT(2026, 12, 1, 9, 0, 0),
            End_Time__c = Datetime.newInstanceGMT(2026, 12, 1, 9, 30, 0),
            Status__c = 'Terminée', Energy__c = 4.5
        );

        Test.startTest();
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-late-reading',
            Borne_Id__c = 'B001',
            Event_Type__c = 'TELEMETRY',
            Status__c = 'En charge',
            Session_Id__c = 'PORTAL-STOPPED',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 9, 30, 2),
            Temperature__c = 30, Voltage__c = 230, Current__c = 16, Energy__c = 5.9
        ));
        Test.stopTest();

        System.assertEquals(4.5, [SELECT Energy__c FROM Session_Recharge__c WHERE External_Id__c = 'PORTAL-STOPPED'].Energy__c);
        System.assertEquals(1, [SELECT Count() FROM Mesure_Borne__c], 'The reading itself is still stored');
    }

    @IsTest
    static void outOfServicePointCannotStartASession() {
        Borne__c borne = [SELECT Id FROM Borne__c WHERE External_Id__c = 'B001'];
        borne.Status__c = 'Hors service';
        borne.Last_Status_Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 8, 0, 0);
        update borne;

        Test.startTest();
        EventBus.publish(new Borne_Telemetry__e(
            Message_Id__c = 'message-start-on-broken-point',
            Borne_Id__c = 'B001',
            Event_Type__c = 'SESSION_STARTED',
            Status__c = 'En charge',
            Session_Id__c = 'SESSION-ON-BROKEN-POINT',
            Client_Id__c = 'CLIENT-001',
            Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 9, 0, 0)
        ));
        Test.stopTest();

        System.assertEquals(0, [SELECT Count() FROM Session_Recharge__c]);
        System.assertEquals('Hors service', [SELECT Status__c FROM Borne__c WHERE Id = :borne.Id].Status__c);
    }

    @IsTest
    static void outOfServicePointIgnoresStatusChangesFromTheCharger() {
        Borne__c borne = [SELECT Id FROM Borne__c WHERE External_Id__c = 'B001'];
        borne.Status__c = 'Hors service';
        borne.Last_Status_Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 8, 0, 0);
        update borne;

        Test.startTest();
        EventBus.publish(new List<Borne_Telemetry__e>{
            new Borne_Telemetry__e(
                Message_Id__c = 'message-charging-on-broken-point',
                Borne_Id__c = 'B001',
                Event_Type__c = 'STATUS_CHANGED',
                Status__c = 'En charge',
                Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 9, 0, 0)
            ),
            new Borne_Telemetry__e(
                Message_Id__c = 'message-available-on-broken-point',
                Borne_Id__c = 'B001',
                Event_Type__c = 'STATUS_CHANGED',
                Status__c = 'Disponible',
                Timestamp__c = Datetime.newInstanceGMT(2026, 12, 1, 9, 1, 0)
            )
        });
        Test.stopTest();

        System.assertEquals('Hors service', [SELECT Status__c FROM Borne__c WHERE Id = :borne.Id].Status__c);
    }
}
