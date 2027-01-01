import { LightningElement } from 'lwc';
import isGuest from '@salesforce/user/isGuest';
import basePath from '@salesforce/community/basePath';
import login from '@salesforce/apex/PortalLoginController.login';

export default class VoltcareLogin extends LightningElement {
    username = '';
    password = '';
    showPassword = false;
    busy = false;
    error;

    connectedCallback() {
        // Already signed in: the login page has nothing to offer, open the portal.
        if (!isGuest) {
            window.location.replace(this.homeUrl);
            return;
        }
        // Coming back with the browser's Back button shows a cached copy of this page:
        // reload it so the server sees the session and redirects.
        this.onPageShow = (event) => { if (event.persisted) window.location.reload(); };
        window.addEventListener('pageshow', this.onPageShow);
    }

    disconnectedCallback() {
        if (this.onPageShow) window.removeEventListener('pageshow', this.onPageShow);
    }

    get homeUrl() { return `${basePath}/`; }
    get forgotUrl() { return `${basePath}/ForgotPassword`; }
    get registerUrl() { return `${basePath}/SelfRegister`; }
    get passwordType() { return this.showPassword ? 'text' : 'password'; }
    get toggleLabel() { return this.showPassword ? 'Hide' : 'Show'; }
    get buttonLabel() { return this.busy ? 'Signing in…' : 'Sign in'; }
    get year() { return new Date().getFullYear(); }

    handleUsername(event) { this.username = event.target.value; this.error = undefined; }
    handlePassword(event) { this.password = event.target.value; this.error = undefined; }
    togglePassword() { this.showPassword = !this.showPassword; }

    async handleSubmit(event) {
        event.preventDefault();
        if (this.busy) return;
        if (!this.username.trim() || !this.password) {
            this.error = 'Enter your username and password.';
            return;
        }
        this.busy = true;
        this.error = undefined;
        try {
            const url = await login({ username: this.username, password: this.password, startUrl: this.startUrl() });
            window.location.assign(url);
        } catch (e) {
            this.error = e?.body?.message || 'Sign-in failed. Please try again.';
            this.password = '';
            this.busy = false;
        }
    }

    // Salesforce sends people to the login page with ?startURL=... when they open a protected page.
    startUrl() {
        const requested = new URLSearchParams(window.location.search).get('startURL');
        return requested || this.homeUrl;
    }
}
