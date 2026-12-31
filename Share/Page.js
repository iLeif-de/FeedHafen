// Runs in the page that Safari shares: only here can the selection be read together with its address.
var ExtensionPreprocessingJS = {
    run: function (parameters) {
        parameters.completionFunction({ link: document.URL, selection: String(window.getSelection()) });
    }
};
