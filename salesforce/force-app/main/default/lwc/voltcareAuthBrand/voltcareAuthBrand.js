import { LightningElement, api } from 'lwc';

const COPY = {
    login: {
        title: 'Keep every charger',
        accent: 'running.',
        lead: 'One place for drivers and technicians of the VoltCare charging network.',
        features: [
            { id: 1, css: 'dot ok', text: 'Live status of every charging point' },
            { id: 2, css: 'dot warn', text: 'AI warns before a charger breaks down' },
            { id: 3, css: 'dot info', text: 'Tickets reach the right technician instantly' }
        ]
    },
    register: {
        title: 'Charge smarter.',
        accent: 'Join VoltCare.',
        lead: 'Create your free driver account in less than a minute.',
        features: [
            { id: 1, css: 'dot ok', text: 'Find a free charging point in seconds' },
            { id: 2, css: 'dot info', text: 'Start and stop your charging session online' },
            { id: 3, css: 'dot warn', text: 'Report a problem and follow its repair' }
        ]
    }
};

/** Left-hand brand panel shared by the login and sign-up pages. */
export default class VoltcareAuthBrand extends LightningElement {
    @api mode = 'login';
    get copy() { return COPY[this.mode] || COPY.login; }
}
