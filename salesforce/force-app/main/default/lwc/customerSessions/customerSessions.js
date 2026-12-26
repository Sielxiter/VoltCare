import { LightningElement } from 'lwc';
import getActiveSession from '@salesforce/apex/CustomerSessionController.getActiveSession';
import getMySessions from '@salesforce/apex/CustomerSessionController.getMySessions';
import stopSession from '@salesforce/apex/CustomerSessionController.stopSession';

export default class CustomerSessions extends LightningElement {
    activeSession;
    sessions = [];
    loading = true;
    stopping = false;
    error;
    message;

    connectedCallback() { this.refresh(); }

    async refresh() {
        this.loading = true;
        this.error = undefined;
        try {
            const [active, history] = await Promise.all([getActiveSession(), getMySessions()]);
            this.activeSession = active;
            this.sessions = history
                .filter((session) => session.status !== 'En cours')
                .map((session) => ({ ...session, statusLabel: session.status === 'Terminée' ? 'Completed' : 'Interrupted' }));
        } catch (error) {
            this.error = error?.body?.message || 'Your charging activity could not be loaded.';
        } finally {
            this.loading = false;
        }
    }

    async stopCharging(event) {
        this.stopping = true;
        this.error = undefined;
        this.message = undefined;
        try {
            await stopSession({ sessionId: event.currentTarget.dataset.id });
            this.message = 'Charging session stopped.';
            await this.refresh();
        } catch (error) {
            this.error = error?.body?.message || 'The charging session could not be stopped.';
        } finally {
            this.stopping = false;
        }
    }

    get notLoading() { return !this.loading && !this.error; }
    get hasHistory() { return !this.loading && !this.error && this.sessions.length > 0; }
    get historyEmpty() { return !this.loading && !this.error && this.sessions.length === 0; }
    get sessionCount() { return this.sessions.length; }
}
