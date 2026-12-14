// Compiles a dart2wasm-generated main module from `source` which can then
// be instantiated via the `instantiate` method.
//
// `source` needs to be a `Response` object (or promise thereof) e.g. created
// via the `fetch()` JS API.
export async function compileStreaming(source) {
  const builtins = {builtins: ['js-string'], importedStringConstants: ''};
  return new CompiledApp(
      await _compileStreaming(source, builtins), builtins);
}

// Compiles a dart2wasm-generated wasm module from `bytes` which is then
// instantiable via the `instantiate` method.
export async function compile(bytes) {
  const builtins = {builtins: ['js-string'], importedStringConstants: ''};
  return new CompiledApp(await WebAssembly.compile(bytes, builtins), builtins);
}

let _isCompileStreamingSupported;
async function _compileStreaming(source, builtins) {
  _isCompileStreamingSupported ??= WebAssembly.compileStreaming(
    new Response(
      new Uint8Array([0,97,115,109,1,0,0,0,1,4,1,96,0,0,2,23,1,14,119,97,115,109,58,106,115,45,115,116,114,105,110,103,4,99,97,115,116,0,0]),
      {headers: {'Content-Type': 'application/wasm'}},
    ),
    builtins,
  ).then(() => false, (e) => e instanceof WebAssembly.CompileError);
  if (await _isCompileStreamingSupported) {
    return WebAssembly.compileStreaming(source, builtins);
  }
  return WebAssembly.compile(await (await source).arrayBuffer(), builtins);
}

class CompiledApp {
  constructor(module, builtins) {
    this.module = module;
    this.builtins = builtins;
  }

  // The second argument is an options object containing:
  // `loadDeferredModules` is a JS function that takes an array of module names
  //   matching wasm files produced by the dart2wasm compiler. It also takes a
  //   callback that should be invoked for each loaded module with 2 arguments:
  //   (1) the module name, (2) the loaded module in a format supported by
  //   `WebAssembly.compile` or `WebAssembly.compileStreaming`. The callback
  //   returns a Promise that resolves when the module is instantiated.
  //   loadDeferredModules should return a Promise that resolves when all the
  //   modules have been loaded and the callback promises have resolved.
  // `loadDeferredId` is a JS function that takes load ID produced by the
  //   compiler when the `use-load-ids` option is passed. Each load ID maps to
  //   one or more wasm files as specified in the emitted JSON file. It also
  //   takes a callback that should be invoked for each loaded module with 2
  //   arguments: (1) the module name, (2) the loaded module in a format
  //   supported by `WebAssembly.compile` or `WebAssembly.compileStreaming`.
  //   The callback returns a Promise that resolves when the module is
  //   instantiated.
  //   loadDeferredId should return a Promise that resolves when all the
  //   modules have been loaded and the callback promises have resolved.
  async instantiate(additionalImports, {loadDeferredModules, loadDeferredId} = {}) {
    let dartInstance;

    // Prints to the console
    function printToConsole(value) {
      if (typeof dartPrint == "function") {
        dartPrint(value);
        return;
      }
      if (typeof console == "object" && typeof console.log != "undefined") {
        console.log(value);
        return;
      }
      if (typeof print == "function") {
        print(value);
        return;
      }

      throw "Unable to print message: " + value;
    }

    // A special symbol attached to functions that wrap Dart functions.
    const jsWrappedDartFunctionSymbol = Symbol("JSWrappedDartFunction");

    function finalizeWrapper(dartFunction, wrapped) {
      wrapped.dartFunction = dartFunction;
      wrapped[jsWrappedDartFunctionSymbol] = true;
      return wrapped;
    }

    // Imports
    const dart2wasm = {
            AB: () => globalThis.Math,
      AC: Function.prototype.call.bind(DataView.prototype.setInt32),
      AD: x0 => x0.visualViewport,
      AE: (x0,x1) => x0.getComputedStyle(x1),
      AF: x0 => x0.right,
      AG: x0 => new Uint8Array(x0),
      AH: x0 => x0.state,
      AI: x0 => x0.content,
      AJ: x0 => x0.image,
      AK: (x0,x1) => new Blob(x0,x1),
      AL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      AM: x0 => x0.i,
      AN: (x0,x1) => x0.sqlite3_value_type(x1),
      AO: (x0,x1) => x0.unregister(x1),
      AP: (x0,x1) => globalThis.IDBKeyRange.bound(x0,x1),
      AQ: x0 => x0.userAgent,
      AR: x0 => x0.toJSON(),
      AS: x0 => x0.customData,
      AT: (x0,x1,x2) => globalThis.firebase_app_check.onTokenChanged(x0,x1,x2),
      AU: x0 => globalThis.firebase_firestore.sum(x0),
      AV: (x0,x1) => globalThis.firebase_core.initializeApp(x0,x1),
      AW: x0 => x0.assetBase,
      B: s => printToConsole(s),
      BB: (x0,x1,x2,x3) => x0.addEventListener(x1,x2,x3),
      BC: Function.prototype.call.bind(DataView.prototype.setUint32),
      BD: x0 => x0.devicePixelRatio,
      BE: x0 => x0.documentElement,
      BF: x0 => x0.clientY,
      BG: (x0,x1,x2) => x0.slice(x1,x2),
      BH: (x0,x1) => x0.go(x1),
      BI: x0 => x0.document,
      BJ: x0 => x0.close(),
      BK: (x0,x1,x2,x3) => x0.putImageData(x1,x2,x3),
      BL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      BM: x0 => x0.port1,
      BN: (x0,x1,x2) => x0.sqlite3_extended_result_codes(x1,x2),
      BO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      BP: x0 => x0.length,
      BQ: (x0,x1) => x0.removeItem(x1),
      BR: x0 => x0.priority,
      BS: x0 => x0.message,
      BT: x0 => new firebase_app_check.ReCaptchaV3Provider(x0),
      BU: x0 => globalThis.firebase_firestore.average(x0),
      BV: () => globalThis.firebase_core.SDK_VERSION,
      BW: x0 => x0.loader,
      C: Function.prototype.call.bind(Number.prototype.toString),
      CB: b => !!b,
      CC: Function.prototype.call.bind(DataView.prototype.setInt16),
      CD: x0 => x0.height,
      CE: x0 => x0.computedStyleMap(),
      CF: x0 => x0.clientX,
      CG: (x0,x1) => x0.decode(x1),
      CH: (x0,x1) => x0.querySelectorAll(x1),
      CI: (x0,x1,x2) => x0.insertBefore(x1,x2),
      CJ: (x0,x1,x2,x3,x4) => ({type: x0,data: x1,premultiplyAlpha: x2,colorSpaceConversion: x3,preferAnimation: x4}),
      CK: x0 => x0.arrayBuffer(),
      CL: (x0,x1) => { x0.onerror = x1 },
      CM: (x0,x1) => x0.sqlite3_finalize(x1),
      CN: (x0,x1,x2,x3,x4) => x0.sqlite3_open_v2(x1,x2,x3,x4),
      CO: x0 => new FinalizationRegistry(x0),
      CP: (x0,x1) => x0.get(x1),
      CQ: x0 => x0.localStorage,
      CR: x0 => x0.val(),
      CS: x0 => x0.code,
      CT: x0 => new firebase_app_check.ReCaptchaEnterpriseProvider(x0),
      CU: (x0,x1) => globalThis.firebase_firestore.getAggregateFromServer(x0,x1),
      CV: (x0,x1,x2) => globalThis.firebase_core.registerVersion(x0,x1,x2),
      CW: () => globalThis._flutter,
      D: Function.prototype.call.bind(BigInt.prototype.toString),
      DB: () => globalThis.document,
      DC: Function.prototype.call.bind(DataView.prototype.setUint16),
      DD: x0 => x0.width,
      DE: (x0,x1) => x0.get(x1),
      DF: x0 => x0.changedTouches,
      DG: (x0,x1) => x0.adoptText(x1),
      DH: (x0,x1) => x0.removeProperty(x1),
      DI: x0 => x0.id,
      DJ: x0 => new window.ImageDecoder(x0),
      DK: (x0,x1) => x0.transferFromImageBitmap(x1),
      DL: x0 => x0.error,
      DM: (x0,x1) => x0.sqlite3_reset(x1),
      DN: x0 => x0.sqlite3_initialize(),
      DO: () => globalThis.FinalizationRegistry,
      DP: (x0,x1) => x0.index(x1),
      DQ: (x0,x1) => x0.getItem(x1),
      DR: x0 => x0.key,
      DS: x0 => x0.code,
      DT: x0 => ({provider: x0}),
      DU: x0 => x0.data(),
      DV: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      E: (exn) => {
        let stackString = exn.toString();
        let frames = stackString.split('\n');
        let drop = 4;
        if (frames[0].startsWith('Error')) {
            drop += 1;
        }
        return frames.slice(drop).join('\n');
      },
      EB: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      EC: Function.prototype.call.bind(DataView.prototype.setUint8),
      ED: x0 => x0.screen,
      EE: (o, p) => p in o,
      EF: x0 => x0.key,
      EG: x0 => x0.first(),
      EH: (x0,x1) => x0.add(x1),
      EI: x0 => x0.offsetHeight,
      EJ: x0 => x0.name,
      EK: x0 => x0.rasterEndMilliseconds,
      EL: (x0,x1) => { x0.onsuccess = x1 },
      EM: x0 => x0.buffer,
      EN: (x0,x1,x2,x3) => x0.dart_sqlite3_register_vfs(x1,x2,x3),
      EO: x0 => x0.exports,
      EP: x0 => x0.openKeyCursor(),
      EQ: (x0,x1) => x0.key(x1),
      ER: x0 => x0.toJSON(),
      ES: x0 => x0.name,
      ET: (x0,x1) => globalThis.firebase_app_check.initializeAppCheck(x0,x1),
      EU: (x0,x1,x2) => globalThis.firebase_firestore.where(x0,x1,x2),
      EV: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      F: () => new Error().stack,
      FB: (x0,x1) => x0.focus(x1),
      FC: Function.prototype.call.bind(DataView.prototype.setInt8),
      FD: o => {
        if (o === null || o === undefined) return 0;
        if (typeof(o) === 'string') return 1;
        return 2;
      },
      FE: (x0,x1) => { x0.textContent = x1 },
      FF: x0 => x0.identifier,
      FG: x0 => x0.next(),
      FH: x0 => x0.data,
      FI: x0 => x0.offsetWidth,
      FJ: x0 => x0.repetitionCount,
      FK: x0 => x0.rasterStartMilliseconds,
      FL: x0 => x0.continue(),
      FM: (x0,x1) => x0.sqlite3_errstr(x1),
      FN: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      FO: x0 => x0.call(),
      FP: x0 => x0.primaryKey,
      FQ: x0 => x0.length,
      FR: x0 => x0.ref,
      FS: (x0,x1) => globalThis.firebase_auth.reauthenticateWithPopup(x0,x1),
      FT: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      FU: (x0,x1) => globalThis.firebase_firestore.query(x0,x1),
      FV: (x0,x1) => ({createScript: x0,createScriptURL: x1}),
      G: s => JSON.stringify(s),
      GB: () => ({}),
      GC: Function.prototype.call.bind(DataView.prototype.getInt8),
      GD: x0 => x0.tabIndex,
      GE: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      GF: x0 => x0.touches,
      GG: x0 => x0.current(),
      GH: (x0,x1) => x0.removeAttribute(x1),
      GI: x0 => x0.stopPropagation(),
      GJ: x0 => x0.frameCount,
      GK: x0 => x0.imageBitmaps,
      GL: x0 => x0.result,
      GM: (x0,x1) => x0.sqlite3_errmsg(x1),
      GN: x0 => x0.commit(),
      GO: x0 => x0.instance,
      GP: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      GQ: (x0,x1,x2) => x0.setItem(x1,x2),
      GR: x0 => globalThis.firebase_database.get(x0),
      GS: (x0,x1) => x0.setCustomParameters(x1),
      GT: x0 => ({maxAttempts: x0}),
      GU: () => globalThis.firebase_firestore.and,
      GV: (x0,x1) => x0.createScriptURL(x1),
      H: Function.prototype.call.bind(Number.prototype.toString),
      HB: (o, p, v) => o[p] = v,
      HC: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Int8Array) return 1;
        return 2;
      },
      HD: (x0,x1) => x0.contains(x1),
      HE: x0 => x0.matches,
      HF: x0 => x0.pressure,
      HG: (x0,x1) => new Intl.v8BreakIterator(x0,x1),
      HH: (x0,x1) => { x0.value = x1 },
      HI: x0 => x0.disabled,
      HJ: x0 => x0.selectedTrack,
      HK: (x0,x1) => { x0.height = x1 },
      HL: x0 => x0.target,
      HM: (x0,x1) => x0.sqlite3_error_offset(x1),
      HN: x0 => x0.abort(),
      HO: (x0,x1,x2) => x0.instantiateStreaming(x1,x2),
      HP: x0 => ({autoIncrement: x0}),
      HQ: x0 => x0.baseURI,
      HR: x0 => x0.cancel(),
      HS: (x0,x1) => x0.addScope(x1),
      HT: (x0,x1,x2) => globalThis.firebase_firestore.runTransaction(x0,x1,x2),
      HU: () => globalThis.firebase_firestore.or,
      HV: (x0,x1,x2) => x0.createScript(x1,x2),
      I: Function.prototype.call.bind(String.prototype.indexOf),
      IB: () => [],
      IC: (o, start, length) => new Float64Array(o.buffer, o.byteOffset + start, length),
      ID: x0 => x0.activeElement,
      IE: (x0,x1) => x0.matchMedia(x1),
      IF: x0 => x0.tiltY,
      IG: x0 => x0.v8BreakIterator,
      IH: (x0,x1) => { x0.value = x1 },
      II: (x0,x1) => { x0.min = x1 },
      IJ: x0 => x0.completed,
      IK: (x0,x1) => { x0.width = x1 },
      IL: (x0,x1,x2) => x0.transaction(x1,x2),
      IM: (x0,x1) => x0.sqlite3_extended_errcode(x1),
      IN: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      IO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      IP: (x0,x1,x2) => x0.createObjectStore(x1,x2),
      IQ: x0 => x0.document,
      IR: (x0,x1) => x0.set(x1),
      IS: () => new firebase_auth.GoogleAuthProvider(),
      IT: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      IU: x0 => globalThis.firebase_firestore.limitToLast(x0),
      IV: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      J: (s, p, i) => s.lastIndexOf(p, i),
      JB: (a, i) => a.push(i),
      JC: (o, start, length) => new Float32Array(o.buffer, o.byteOffset + start, length),
      JD: x0 => x0.parentNode,
      JE: x0 => x0.matches,
      JF: x0 => x0.tiltX,
      JG: () => globalThis.Intl,
      JH: x0 => x0.value,
      JI: (x0,x1) => { x0.max = x1 },
      JJ: x0 => x0.ready,
      JK: x0 => x0.convertToBlob(),
      JL: (x0,x1) => x0.objectStore(x1),
      JM: (x0,x1) => x0.sqlite3_step(x1),
      JN: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      JO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      JP: x0 => ({unique: x0}),
      JQ: (x0,x1) => x0.getAttribute(x1),
      JR: (x0,x1) => x0.update(x1),
      JS: (x0,x1) => x0.setCustomParameters(x1),
      JT: x0 => ({serverTimestamps: x0}),
      JU: x0 => globalThis.firebase_firestore.limit(x0),
      JV: (o, p) => delete o[p],
      K: o => o,
      KB: x0 => new Int8Array(x0),
      KC: (o, start, length) => new Uint32Array(o.buffer, o.byteOffset + start, length),
      KD: x0 => x0.tagName,
      KE: o => typeof o === 'function' && o[jsWrappedDartFunctionSymbol] === true,
      KF: x0 => x0.pointerType,
      KG: (x0,x1) => x0.segment(x1),
      KH: x0 => x0.selectionDirection,
      KI: (x0,x1) => { x0.disabled = x1 },
      KJ: x0 => x0.tracks,
      KK: (x0,x1,x2) => new ImageData(x0,x1,x2),
      KL: (x0,x1) => x0.getAllKeys(x1),
      KM: (x0,x1,x2,x3,x4) => x0.dart_sqlite3_bind_blob(x1,x2,x3,x4),
      KN: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      KO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3,x4) { return wasmFunction(f,arguments.length,x0,x1,x2,x3,x4) }),
      KP: (x0,x1,x2,x3) => x0.createIndex(x1,x2,x3),
      KQ: (x0,x1) => x0.debug(x1),
      KR: x0 => globalThis.firebase_database.onDisconnect(x0),
      KS: (x0,x1) => x0.addScope(x1),
      KT: x0 => x0.fromCache,
      KU: () => globalThis.firebase_firestore.endBefore,
      KV: (x0,x1) => { x0.text = x1 },
      L: o => {
        if (o === undefined || o === null) return 0;
        if (typeof o === 'number') return 1;
        return 2;
      },
      LB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI8ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      LC: (o, start, length) => new Int32Array(o.buffer, o.byteOffset + start, length),
      LD: x0 => x0.target,
      LE: f => f.dartFunction,
      LF: x0 => x0.pointerId,
      LG: x0 => x0.index,
      LH: x0 => x0.selectionStart,
      LI: (x0,x1) => { x0.scrollLeft = x1 },
      LJ: () => globalThis.window.ImageDecoder,
      LK: (x0,x1) => x0.getContext(x1),
      LL: x0 => x0.key,
      LM: (x0,x1) => x0.dart_sqlite3_malloc(x1),
      LN: (x0,x1) => { x0.onerror = x1 },
      LO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      LP: x0 => x0.oldVersion,
      LQ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      LR: x0 => x0.committed,
      LS: x0 => new firebase_auth.OAuthProvider(x0),
      LT: x0 => x0.hasPendingWrites,
      LU: () => globalThis.firebase_firestore.endAt,
      LV: (x0,x1) => { x0.text = x1 },
      M: x0 => x0.index,
      MB: x0 => new Uint8Array(x0),
      MC: (o, start, length) => new Uint16Array(o.buffer, o.byteOffset + start, length),
      MD: x0 => x0.clientY,
      ME: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      MF: x0 => x0.getCoalescedEvents(),
      MG: x0 => x0.next(),
      MH: x0 => x0.selectionEnd,
      MI: (x0,x1) => { x0.spellcheck = x1 },
      MJ: x0 => x0.status,
      MK: (x0,x1) => new OffscreenCanvas(x0,x1),
      ML: (o, t) => typeof o === t,
      MM: (x0,x1,x2,x3,x4) => x0.dart_sqlite3_bind_text(x1,x2,x3,x4),
      MN: x0 => new DOMException(x0),
      MO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      MP: () => globalThis.indexedDB,
      MQ: x0 => ({createScriptURL: x0}),
      MR: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      MS: x0 => x0.delete(),
      MT: x0 => x0.metadata,
      MU: () => globalThis.firebase_firestore.startAfter,
      MV: x0 => x0.trustedTypes,
      N: o => String(o),
      NB: x0 => new Uint8ClampedArray(x0),
      NC: (o, start, length) => new Int16Array(o.buffer, o.byteOffset + start, length),
      ND: x0 => x0.clientX,
      NE: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      NF: s => s.trimLeft(),
      NG: x0 => x0.value,
      NH: x0 => x0.value,
      NI: (x0,x1) => { x0.disabled = x1 },
      NJ: x0 => x0.response,
      NK: x0 => x0.allocationSize(),
      NL: x0 => x0.close(),
      NM: (x0,x1,x2,x3) => x0.sqlite3_bind_double(x1,x2,x3),
      NN: x0 => x0.error,
      NO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      NP: (x0,x1) => ({name: x0,length: x1}),
      NQ: (x0,x1,x2) => x0.createPolicy(x1,x2),
      NR: x0 => ({applyLocally: x0}),
      NS: x0 => x0.reload(),
      NT: x0 => x0.toArray(),
      NU: () => globalThis.firebase_firestore.startAt,
      NV: (x0,x1) => { x0.crossOrigin = x1 },
      O: o => o === undefined,
      OB: x0 => new Int16Array(x0),
      OC: (o, start, length) => new Uint8ClampedArray(o.buffer, o.byteOffset + start, length),
      OD: (x0,x1,x2) => x0.addEventListener(x1,x2),
      OE: (p, s, f) => p.then(s, (e) => f(e, e === undefined)),
      OF: s => s.toUpperCase(),
      OG: x0 => x0.done,
      OH: x0 => x0.selectionDirection,
      OI: (a, i) => a.splice(i, 1),
      OJ: (x0,x1,x2) => x0.setRequestHeader(x1,x2),
      OK: (x0,x1) => x0.copyTo(x1),
      OL: (x0,x1) => x0.delete(x1),
      OM: (x0,x1,x2,x3) => x0.sqlite3_bind_int64(x1,x2,x3),
      ON: (x0,x1) => { x0.onabort = x1 },
      OO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      OP: (x0,x1) => x0.update(x1),
      OQ: (x0,x1) => x0.createScriptURL(x1),
      OR: (x0,x1,x2) => globalThis.firebase_database.runTransaction(x0,x1,x2),
      OS: x0 => x0.providerId,
      OT: x0 => x0.toUint8Array(),
      OU: (x0,x1) => globalThis.firebase_firestore.orderBy(x0,x1),
      OV: (x0,x1) => { x0.type = x1 },
      P: (x0,x1) => x0.exec(x1),
      PB: x0 => new Uint16Array(x0),
      PC: (o, start, length) => new Uint8Array(o.buffer, o.byteOffset + start, length),
      PD: (x0,x1,x2) => x0.setAttribute(x1,x2),
      PE: (o, i) => o[i],
      PF: x0 => x0.pop(),
      PG: (o, m, a) => o[m].apply(o, a),
      PH: x0 => x0.selectionStart,
      PI: a => a.pop(),
      PJ: (x0,x1) => { x0.responseType = x1 },
      PK: (x0,x1) => { x0.height = x1 },
      PL: (x0,x1,x2) => x0.put(x1,x2),
      PM: x0 => globalThis.BigInt(x0),
      PN: (x0,x1) => { x0.oncomplete = x1 },
      PO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      PP: x0 => x0.name,
      PQ: x0 => x0.head,
      PR: (x0,x1) => ({committed: x0,snapshot: x1}),
      PS: x0 => x0.tenantId,
      PT: () => globalThis.firebase_firestore.Bytes,
      PU: x0 => globalThis.firebase_firestore.deleteDoc(x0),
      PV: x0 => x0.close(),
      Q: (x0,x1) => { x0.lastIndex = x1 },
      QB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI16ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      QC: (o, start, length) => new Int8Array(o.buffer, o.byteOffset + start, length),
      QD: (x0,x1) => x0.closest(x1),
      QE: o => o.length,
      QF: x0 => x0.flags,
      QG: x0 => x0.iterator,
      QH: x0 => x0.selectionEnd,
      QI: x0 => new WeakRef(x0),
      QJ: () => new XMLHttpRequest(),
      QK: (x0,x1) => { x0.width = x1 },
      QL: (x0,x1) => x0.createObjectStore(x1),
      QM: (o, a) => o + a,
      QN: (x0,x1,x2) => globalThis.Atomics.wait(x0,x1,x2),
      QO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      QP: x0 => globalThis.IDBKeyRange.only(x0),
      QQ: (x0,x1) => { x0.nonce = x1 },
      QR: x0 => x0.snapshot,
      QS: x0 => x0.refreshToken,
      QT: () => globalThis.firebase_firestore.VectorValue,
      QU: (x0,x1,x2) => globalThis.firebase_firestore.setDoc(x0,x1,x2),
      QV: x0 => x0.disconnect(),
      R: o => o,
      RB: x0 => new Int32Array(x0),
      RC: (x0,x1) => x0.querySelector(x1),
      RD: (ms, c) =>
      setTimeout(() => dartInstance.exports.$invokeCallback(c),ms),
      RE: o => {
        if (o === undefined) return 1;
        var type = typeof o;
        if (type === 'boolean') return 2;
        if (type === 'number') return 3;
        if (type === 'string') return 4;
        if (o instanceof Array) return 5;
        if (ArrayBuffer.isView(o)) {
          if (o instanceof Int8Array) return 6;
          if (o instanceof Uint8Array) return 7;
          if (o instanceof Uint8ClampedArray) return 8;
          if (o instanceof Int16Array) return 9;
          if (o instanceof Uint16Array) return 10;
          if (o instanceof Int32Array) return 11;
          if (o instanceof Uint32Array) return 12;
          if (o instanceof Float32Array) return 13;
          if (o instanceof Float64Array) return 14;
          if (o instanceof DataView) return 15;
        }
        if (o instanceof ArrayBuffer) return 16;
        // Feature check for `SharedArrayBuffer` before doing a type-check.
        if (globalThis.SharedArrayBuffer !== undefined &&
            o instanceof SharedArrayBuffer) {
            return 17;
        }
        if (o instanceof Promise) return 18;
        return 19;
      },
      RF: (a, s) => a.join(s),
      RG: () => globalThis.Symbol,
      RH: (x0,x1) => { x0.name = x1 },
      RI: x0 => x0.deref(),
      RJ: () => {
        // On browsers return `globalThis.location.href`
        if (globalThis.location != null) {
          return globalThis.location.href;
        }
        return null;
      },
      RK: (x0,x1) => x0.toDataURL(x1),
      RL: x0 => x0.version,
      RM: (o, a) => o * a,
      RN: (x0,x1) => globalThis.Atomics.load(x0,x1),
      RO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      RP: (x0,x1) => x0.getKey(x1),
      RQ: (x0,x1) => x0.querySelectorAll(x1),
      RR: x0 => x0.committed,
      RS: x0 => x0.phoneNumber,
      RT: x0 => x0.longitude,
      RU: (x0,x1) => globalThis.firebase_firestore.setDoc(x0,x1),
      RV: (x0,x1) => { x0.src = x1 },
      S: (s, m) => {
        try {
          return new RegExp(s, m);
        } catch (e) {
          return String(e);
        }
      },
      SB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI32ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      SC: (x0,x1) => x0.item(x1),
      SD: (handle) => clearTimeout(handle),
      SE: x0 => x0.language,
      SF: (x0,x1) => x0.error(x1),
      SG: (x0,x1) => new Intl.Segmenter(x0,x1),
      SH: (x0,x1) => { x0.placeholder = x1 },
      SI: () => globalThis.WeakRef,
      SJ: (x0,x1) => x0.item(x1),
      SK: (x0,x1,x2,x3) => x0.drawImage(x1,x2,x3),
      SL: x0 => x0.objectStoreNames,
      SM: (x0,x1,x2) => x0.sqlite3_bind_null(x1,x2),
      SN: (x0,x1,x2) => globalThis.Atomics.notify(x0,x1,x2),
      SO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      SP: (x0,x1) => x0.put(x1),
      SQ: (x0,x1) => x0.item(x1),
      SR: (x0,x1) => globalThis.firebase_database.child(x0,x1),
      SS: x0 => x0.lastSignInTime,
      ST: x0 => x0.latitude,
      SU: x0 => globalThis.firebase_firestore.getDoc(x0),
      SV: x0 => x0.pause(),
      T: o => o instanceof RegExp,
      TB: x0 => new Uint32Array(x0),
      TC: x0 => x0.length,
      TD: x0 => x0.maxTouchPoints,
      TE: (x0,x1,x2,x3) => x0.register(x1,x2,x3),
      TF: () => globalThis.console,
      TG: x0 => x0.Segmenter,
      TH: (x0,x1) => { x0.autocomplete = x1 },
      TI: (o, offsetInBytes, lengthInBytes) => {
        var dst = new ArrayBuffer(lengthInBytes);
        new Uint8Array(dst).set(new Uint8Array(o, offsetInBytes, lengthInBytes));
        return new DataView(dst);
      },
      TJ: (x0,x1) => x0.removeChild(x1),
      TK: (x0,x1,x2,x3,x4,x5,x6,x7,x8,x9) => x0.drawImage(x1,x2,x3,x4,x5,x6,x7,x8,x9),
      TL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      TM: (x0,x1) => x0.sqlite3_bind_parameter_count(x1),
      TN: (x0,x1,x2) => globalThis.Atomics.store(x0,x1,x2),
      TO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      TP: (x0,x1,x2) => x0.postMessage(x1,x2),
      TQ: x0 => x0.nonce,
      TR: (x0,x1) => globalThis.firebase_database.set(x0,x1),
      TS: x0 => x0.creationTime,
      TT: () => globalThis.firebase_firestore.GeoPoint,
      TU: x0 => globalThis.firebase_firestore.getDocFromServer(x0),
      TV: x0 => x0.currentTime,
      U: (string, times) => string.repeat(times),
      UB: x0 => new Float32Array(x0),
      UC: (x0,x1) => x0.querySelectorAll(x1),
      UD: x0 => x0.platform,
      UE: () => globalThis.window.FinalizationRegistry,
      UF: s => s.trimRight(),
      UG: x0 => x0.buffer,
      UH: (x0,x1) => { x0.type = x1 },
      UI: (a, s, e) => a.slice(s, e),
      UJ: (x0,x1) => x0.appendChild(x1),
      UK: (x0,x1) => x0.getContext(x1),
      UL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      UM: (x0,x1) => x0.sqlite3_stmt_isexplain(x1),
      UN: (x0,x1,x2) => x0.setInt32(x1,x2),
      UO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      UP: x0 => x0.port2,
      UQ: x0 => x0.length,
      UR: (x0,x1) => globalThis.firebase_database.update(x0,x1),
      US: x0 => x0.metadata,
      UT: (x0,x1) => x0.data(x1),
      UU: x0 => globalThis.firebase_firestore.getDocFromCache(x0),
      UV: x0 => x0.resume(),
      V: o => o,
      VB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmF32ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      VC: (x0,x1) => x0.getAttribute(x1),
      VD: s => new Date(s * 1000).getTimezoneOffset() * 60,
      VE: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      VF: x0 => x0.blur(),
      VG: x0 => x0.wasmMemory,
      VH: (x0,x1) => { x0.name = x1 },
      VI: x0 => x0.naturalHeight,
      VJ: x0 => x0.click(),
      VK: x0 => x0.format,
      VL: (x0,x1) => { x0.onupgradeneeded = x1 },
      VM: (x0,x1) => x0.dart_sqlite3_free(x1),
      VN: (x0,x1,x2) => x0.setBigInt64(x1,x2),
      VO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      VP: x0 => x0.terminate(),
      VQ: (x0,x1) => { x0.src = x1 },
      VR: (x0,x1) => globalThis.firebase_database.ref(x0,x1),
      VS: x0 => x0.isAnonymous,
      VT: x0 => x0.nanoseconds,
      VU: x0 => x0.source,
      VV: x0 => x0.play(),
      W: o => {
        if (o === undefined || o === null) return 0;
        if (typeof o === 'boolean') return 1;
        return 2;
      },
      WB: x0 => new Float64Array(x0),
      WC: x0 => x0.remove(),
      WD: Date.now,
      WE: x0 => new window.FinalizationRegistry(x0),
      WF: x0 => x0.button,
      WG: () => globalThis.window._flutter_skwasmInstance,
      WH: (x0,x1) => { x0.placeholder = x1 },
      WI: x0 => x0.naturalWidth,
      WJ: x0 => x0.length,
      WK: (x0,x1,x2,x3,x4) => x0.getImageData(x1,x2,x3,x4),
      WL: x0 => x0.indexedDB,
      WM: (x0,x1,x2,x3,x4,x5,x6) => x0.sqlite3_prepare_v3(x1,x2,x3,x4,x5,x6),
      WN: x0 => new Worker(x0),
      WO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      WP: (x0,x1) => new SharedWorker(x0,x1),
      WQ: (x0,x1) => { x0.src = x1 },
      WR: x0 => globalThis.firebase_database.goOffline(x0),
      WS: x0 => x0.emailVerified,
      WT: x0 => x0.seconds,
      WU: x0 => ({source: x0}),
      WV: (x0,x1) => { x0.currentTime = x1 },
      X: x0 => x0.dotAll,
      XB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmF64ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      XC: (x0,x1) => x0.appendChild(x1),
      XD: (x0,x1) => x0.contains(x1),
      XE: (x0,x1) => x0.unregister(x1),
      XF: (x0,x1) => x0.prepend(x1),
      XG: () => new TextDecoder(),
      XH: (x0,x1) => { x0.scrollTop = x1 },
      XI: (x0,x1) => x0.createElement(x1),
      XJ: x0 => x0.children,
      XK: x0 => x0.data,
      XL: x0 => x0.self,
      XM: (x0,x1,x2,x3,x4,x5) => x0.sqlite3_exec(x1,x2,x3,x4,x5),
      XN: (x0,x1,x2) => new DataView(x0,x1,x2),
      XO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      XP: x0 => x0.start(),
      XQ: (x0,x1) => { x0.defer = x1 },
      XR: x0 => x0.displayName,
      XS: x0 => x0.email,
      XT: () => globalThis.firebase_firestore.Timestamp,
      XU: x0 => x0.metadata,
      XV: x0 => x0.state,
      Y: x0 => x0.unicode,
      YB: x0 => new ArrayBuffer(x0),
      YC: (x0,x1) => x0.append(x1),
      YD: (decoder, codeUnits) => decoder.decode(codeUnits),
      YE: x0 => x0.preventDefault(),
      YF: x0 => x0.parentElement,
      YG: (map, o, v) => map.set(o, v),
      YH: (x0,x1,x2) => x0.setSelectionRange(x1,x2),
      YI: (x0,x1) => { x0.pointerEvents = x1 },
      YJ: (x0,x1) => x0.createElement(x1),
      YK: (o, p) => p in o,
      YL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      YM: (x0,x1) => x0.sqlite3_changes(x1),
      YN: () => globalThis.Uint8Array,
      YO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      YP: x0 => x0.port,
      YQ: (x0,x1) => { x0.async = x1 },
      YR: x0 => x0.uid,
      YS: x0 => globalThis.firebase_auth.multiFactor(x0),
      YT: () => globalThis.firebase_firestore.DocumentReference,
      YU: x0 => x0.doc,
      YV: () => new AudioContext(),
      Z: x0 => x0.ignoreCase,
      ZB: (x0,x1,x2) => new Uint8Array(x0,x1,x2),
      ZC: (x0,x1,x2,x3) => x0.setProperty(x1,x2,x3),
      ZD: () => new TextDecoder("utf-8", {fatal: true}),
      ZE: x0 => x0.parent,
      ZF: x0 => x0.innerHeight,
      ZG: (map, o) => map.get(o),
      ZH: (x0,x1,x2) => x0.setSelectionRange(x1,x2),
      ZI: (x0,x1) => { x0.height = x1 },
      ZJ: (x0,x1) => { x0.download = x1 },
      ZK: x0 => x0.groups,
      ZL: (x0,x1,x2) => x0.request(x1,x2),
      ZM: (x0,x1) => x0.sqlite3_last_insert_rowid(x1),
      ZN: x0 => x0.communicationBuffer,
      ZO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      ZP: x0 => x0.canvasKitMaximumSurfaces,
      ZQ: x0 => x0.trustedTypes,
      ZR: x0 => x0.photoURL,
      ZS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      ZT: x0 => x0.path,
      ZU: x0 => x0.newIndex,
      ZV: (x0,x1) => x0.createMediaElementSource(x1),
      a: x0 => x0.multiline,
      aB: (x0,x1,x2) => new DataView(x0,x1,x2),
      aC: x0 => x0.style,
      aD: () => new TextDecoder("utf-8", {fatal: false}),
      aE: x0 => x0.timeStamp,
      aF: x0 => x0.innerWidth,
      aG: () => new WeakMap(),
      aH: s => {
        if (/[[\]{}()*+?.\\^$|]/.test(s)) {
            s = s.replace(/[[\]{}()*+?.\\^$|]/g, '\\$&');
        }
        return s;
      },
      aI: (x0,x1) => { x0.width = x1 },
      aJ: (x0,x1) => { x0.href = x1 },
      aK: x0 => x0.abort(),
      aL: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      aM: x0 => globalThis.Number(x0),
      aN: () => globalThis.Int32Array,
      aO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      aP: x0 => x0.nextSibling,
      aQ: () => globalThis.console,
      aR: x0 => x0.providerData,
      aS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      aT: x0 => x0.ref,
      aU: x0 => x0.oldIndex,
      aV: x0 => x0.createGain(),
      b: (exn) => {
        if (exn instanceof Error) {
          return exn.stack;
        } else {
          return null;
        }
      },
      bB: (o, p) => o[p],
      bC: x0 => x0.debugShowSemanticsNodes,
      bD: (a, i, v) => a[i] = v,
      bE: (x0,x1) => x0.hasAttribute(x1),
      bF: x0 => x0.height,
      bG: (d, digits) => d.toFixed(digits),
      bH: x0 => x0.keyCode,
      bI: x0 => x0.style,
      bJ: () => globalThis.document,
      bK: () => new AbortController(),
      bL: (o, p, v) => o[p] = v,
      bM: x0 => globalThis.Number.isSafeInteger(x0),
      bN: x0 => x0.byteLength,
      bO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      bP: (x0,x1) => x0.debug(x1),
      bQ: x0 => x0.trustedTypes,
      bR: x0 => x0.toJSON(),
      bS: (x0,x1,x2) => x0.onIdTokenChanged(x1,x2),
      bT: (x0,x1) => x0.get(x1),
      bU: x0 => x0.type,
      bV: x0 => x0.createStereoPanner(),
      c: () => globalThis.Promise.resolve(),
      cB: (o) => new DataView(o.buffer, o.byteOffset, o.byteLength),
      cC: (x0,x1) => x0.warn(x1),
      cD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI8ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      cE: x0 => x0.type,
      cF: x0 => x0.width,
      cG: x0 => x0.maxHeight,
      cH: (x0,x1) => x0.scrollIntoView(x1),
      cI: (x0,x1) => { x0.src = x1 },
      cJ: (x0,x1) => x0.querySelector(x1),
      cK: (x0,x1,x2,x3,x4,x5) => ({method: x0,headers: x1,body: x2,credentials: x3,redirect: x4,signal: x5}),
      cL: (o,s,v) => o[s] = v,
      cM: (o, a) => o % a,
      cN: x0 => x0.synchronizationBuffer,
      cO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      cP: (a, i) => a.splice(i, 1)[0],
      cQ: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      cR: x0 => x0.user,
      cS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      cT: (x0,x1) => globalThis.firebase_firestore.doc(x0,x1),
      cU: x0 => x0.docChanges(),
      cV: (x0,x1) => x0.connect(x1),
      d: (x0,x1) => x0.then(x1),
      dB: Function.prototype.call.bind(Object.getOwnPropertyDescriptor(DataView.prototype, 'byteLength').get),
      dC: x0 => x0.console,
      dD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI16ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      dE: (x0,x1) => x0.getModifierState(x1),
      dF: x0 => x0.clientHeight,
      dG: x0 => x0.maxWidth,
      dH: x0 => x0.multiViewEnabled,
      dI: () => globalThis.document,
      dJ: x0 => x0.body,
      dK: (x0,x1) => globalThis.fetch(x0,x1),
      dL: () => Symbol("jsBoxedDartObjectProperty"),
      dM: (o, a) => o / a,
      dN: (x0,x1,x2) => x0.postMessage(x1,x2),
      dO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      dP: x0 => x0.hostElement,
      dQ: x0 => { globalThis.onGoogleLibraryLoad = x0 },
      dR: x0 => x0.idToken,
      dS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      dT: (x0,x1,x2) => x0.set(x1,x2),
      dU: x0 => x0.docs,
      dV: x0 => x0.load(),
      e: (c) =>
      queueMicrotask(() => dartInstance.exports.$invokeCallback(c)),
      eB: o => o.byteOffset,
      eC: () => globalThis.window,
      eD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI32ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      eE: x0 => x0.buttons,
      eF: x0 => x0.clientWidth,
      eG: x0 => x0.minHeight,
      eH: (x0,x1) => x0.replaceWith(x1),
      eI: x0 => x0.src,
      eJ: (x0,x1) => { x0.id = x1 },
      eK: (x0,x1) => x0.get(x1),
      eL: x0 => x0.locks,
      eM: (x0,x1,x2) => x0.sqlite3_column_name(x1,x2),
      eN: x0 => new SharedArrayBuffer(x0),
      eO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      eP: x0 => x0.location,
      eQ: (x0,x1,x2) => x0.setAttribute(x1,x2),
      eR: x0 => x0.secret,
      eS: (x0,x1,x2) => x0.onAuthStateChanged(x1,x2),
      eT: x0 => globalThis.firebase_firestore.Timestamp.fromMillis(x0),
      eU: x0 => globalThis.firebase_firestore.getDocs(x0),
      eV: x0 => x0.destination,
      f: (x0,x1) => x0.didCreateEngineInitializer(x1),
      fB: o => o.buffer,
      fC: (o, c) => o instanceof c,
      fD: (s) => +s,
      fE: x0 => x0.ctrlKey,
      fF: x0 => x0.isConnected,
      fG: x0 => x0.minWidth,
      fH: (x0,x1) => { x0.className = x1 },
      fI: x0 => x0.decode(),
      fJ: () => new FileReader(),
      fK: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      fL: () => globalThis.navigator,
      fM: (x0,x1,x2) => x0.sqlite3_column_blob(x1,x2),
      fN: (x0,x1,x2,x3) => ({clientVersion: x0,root: x1,synchronizationBuffer: x2,communicationBuffer: x3}),
      fO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      fP: (x0,x1) => x0.getModifierState(x1),
      fQ: () => globalThis.removeSplashFromWeb(),
      fR: x0 => x0.accessToken,
      fS: (x0,x1,x2) => ({errorMap: x0,persistence: x1,popupRedirectResolver: x2}),
      fT: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      fU: x0 => globalThis.firebase_firestore.getDocsFromServer(x0),
      fV: (x0,x1) => { x0.value = x1 },
      g: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      gB: Function.prototype.call.bind(DataView.prototype.getUint8),
      gC: (x0,x1) => x0[x1],
      gD: s => {
        if (!/^\s*[+-]?(?:Infinity|NaN|(?:\.\d+|\d+(?:\.\d*)?)(?:[eE][+-]?\d+)?)\s*$/.test(s)) {
          return NaN;
        }
        return parseFloat(s);
      },
      gE: x0 => x0.getBoundingClientRect(),
      gF: x0 => x0.head,
      gG: x0 => x0.debugSkipFontRetryDelay,
      gH: (x0,x1) => { x0.tabIndex = x1 },
      gI: (x0,x1,x2,x3) => x0.open(x1,x2,x3),
      gJ: (x0,x1) => x0.readAsArrayBuffer(x1),
      gK: (x0,x1) => x0.forEach(x1),
      gL: () => new MessageChannel(),
      gM: (x0,x1,x2) => x0.sqlite3_column_bytes(x1,x2),
      gN: x0 => x0.close(),
      gO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3,x4) { return wasmFunction(f,arguments.length,x0,x1,x2,x3,x4) }),
      gP: x0 => x0.metaKey,
      gQ: x0 => x0.message,
      gR: x0 => x0.signInMethod,
      gS: (x0,x1) => globalThis.firebase_auth.initializeAuth(x0,x1),
      gT: () => globalThis.firebase_firestore.deleteField(),
      gU: x0 => globalThis.firebase_firestore.getDocsFromCache(x0),
      gV: x0 => x0.gain,
      h: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      hB: (b, o) => new DataView(b, o),
      hC: x0 => x0.length,
      hD: s => s.trim(),
      hE: x0 => x0.y,
      hF: (x0,x1) => { x0.content = x1 },
      hG: x0 => x0.status,
      hH: (x0,x1) => { x0.action = x1 },
      hI: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      hJ: x0 => x0.result,
      hK: x0 => x0.name,
      hL: x0 => new BroadcastChannel(x0),
      hM: (x0,x1,x2) => x0.sqlite3_column_text(x1,x2),
      hN: x0 => x0.getSize(),
      hO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      hP: x0 => x0.altKey,
      hQ: x0 => globalThis.firebase_database.goOnline(x0),
      hR: x0 => x0.providerId,
      hS: () => globalThis.firebase_auth.browserPopupRedirectResolver,
      hT: () => globalThis.firebase_firestore.serverTimestamp(),
      hU: x0 => x0.path,
      hV: x0 => x0.code,
      i: (x0,x1) => ({initializeEngine: x0,autoStart: x1}),
      iB: (b, o, l) => new DataView(b, o, l),
      iC: (string, token) => string.split(token),
      iD: x0 => x0.classList,
      iE: x0 => x0.x,
      iF: (x0,x1) => { x0.name = x1 },
      iG: (x0,x1,x2) => x0.set(x1,x2),
      iH: (x0,x1) => { x0.method = x1 },
      iI: (x0,x1,x2) => x0.addEventListener(x1,x2),
      iJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      iK: x0 => x0.statusText,
      iL: x0 => globalThis.Array.isArray(x0),
      iM: (x0,x1,x2) => x0.sqlite3_column_double(x1,x2),
      iN: (x0,x1) => x0.truncate(x1),
      iO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      iP: x0 => x0.ctrlKey,
      iQ: (x0,x1) => globalThis.firebase_database.getDatabase(x0,x1),
      iR: x0 => globalThis.firebase_auth.OAuthProvider.credentialFromResult(x0),
      iS: () => globalThis.firebase_auth.debugErrorMap,
      iT: x0 => ({merge: x0}),
      iU: (x0,x1) => globalThis.firebase_firestore.collection(x0,x1),
      iV: x0 => x0.message,
      j: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      jB: Function.prototype.call.bind(DataView.prototype.getFloat64),
      jC: o => o instanceof Array,
      jD: x0 => x0.relatedTarget,
      jE: x0 => x0.top,
      jF: (x0,x1) => x0.removeChild(x1),
      jG: x0 => x0.arrayBuffer(),
      jH: (x0,x1) => { x0.noValidate = x1 },
      jI: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      jJ: (x0,x1,x2,x3) => x0.addEventListener(x1,x2,x3),
      jK: x0 => x0.url,
      jL: x0 => x0.table,
      jM: (x0,x1,x2) => x0.sqlite3_column_int64(x1,x2),
      jN: x0 => ({at: x0}),
      jO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      jP: x0 => x0.isComposing,
      jQ: x0 => globalThis.firebase_core.getApp(x0),
      jR: x0 => x0.username,
      jS: () => globalThis.firebase_auth.browserSessionPersistence,
      jT: x0 => new firebase_firestore.FieldPath(x0),
      jU: (x0,x1) => globalThis.firebase_firestore.collectionGroup(x0,x1),
      jV: x0 => x0.error,
      k: x0 => new Promise(x0),
      kB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Float64Array) return 1;
        return 2;
      },
      kC: (a, i) => a[i],
      kD: x0 => x0.hasFocus(),
      kE: x0 => x0.left,
      kF: x0 => x0.firstChild,
      kG: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof ArrayBuffer) return 1;
        if (globalThis.SharedArrayBuffer !== undefined &&
            o instanceof SharedArrayBuffer) {
          return 2;
        }
        return 3;
      },
      kH: x0 => x0.click(),
      kI: x0 => x0.send(),
      kJ: (x0,x1,x2,x3) => x0.removeEventListener(x1,x2,x3),
      kK: x0 => x0.status,
      kL: x0 => x0.kind,
      kM: (x0,x1,x2) => x0.sqlite3_column_type(x1,x2),
      kN: x0 => x0.flush(),
      kO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      kP: x0 => x0.code,
      kQ: () => globalThis.firebase_core.getApp(),
      kR: x0 => x0.providerId,
      kS: () => globalThis.firebase_auth.browserLocalPersistence,
      kT: (x0,x1) => new firebase_firestore.FieldPath(x0,x1),
      kU: (x0,x1,x2) => x0.set(x1,x2),
      kV: x0 => x0.duration,
      l: (x0,x1,x2) => x0.call(x1,x2),
      lB: Function.prototype.call.bind(DataView.prototype.setFloat64),
      lC: a => a.length,
      lD: x0 => x0.shiftKey,
      lE: x0 => x0.scrollTop,
      lF: x0 => x0.viewConstraints,
      lG: (x0,x1) => x0.fetch(x1),
      lH: (x0,x1) => x0.getElementsByClassName(x1),
      lI: x0 => x0.close(),
      lJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      lK: x0 => x0.getReader(),
      lL: x0 => x0.data,
      lM: (x0,x1) => x0.sqlite3_column_count(x1),
      lN: (x0,x1) => x0.write(x1),
      lO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      lP: x0 => x0.repeat,
      lQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      lR: x0 => x0.profile,
      lS: () => globalThis.firebase_auth.indexedDBLocalPersistence,
      lT: (x0,x1,x2) => new firebase_firestore.FieldPath(x0,x1,x2),
      lU: (x0,x1) => x0.delete(x1),
      lV: (x0,x1) => { x0.playbackRate = x1 },
      m: (constructor, args) => {
        const factoryFunction = constructor.bind.apply(
            constructor, [null, ...args]);
        return new factoryFunction();
      },
      mB: (t, s) => t.set(s),
      mC: (x0,x1) => x0.test(x1),
      mD: x0 => x0.body,
      mE: x0 => x0.offsetTop,
      mF: x0 => x0.hostElement,
      mG: x0 => x0.fontFallbackBaseUrl,
      mH: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmF32ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      mI: x0 => x0.height,
      mJ: () => new XMLHttpRequest(),
      mK: x0 => x0.read(),
      mL: (x0,x1) => x0.postMessage(x1),
      mM: (x0,x1) => x0.sqlite3_close_v2(x1),
      mN: (x0,x1,x2) => x0.write(x1,x2),
      mO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      mP: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      mQ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      mR: x0 => x0.isNewUser,
      mS: (x0,x1) => globalThis.firebase_auth.signInWithPopup(x0,x1),
      mT: (x0,x1,x2,x3) => new firebase_firestore.FieldPath(x0,x1,x2,x3),
      mU: x0 => x0.commit(),
      mV: (x0,x1) => { x0.loop = x1 },
      n: x0 => new Array(x0),
      nB: Function.prototype.call.bind(DataView.prototype.setFloat32),
      nC: x0 => x0.userAgent,
      nD: x0 => x0.visibilityState,
      nE: x0 => x0.scrollLeft,
      nF: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      nG: (handle) => clearInterval(handle),
      nH: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmF64ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      nI: x0 => x0.width,
      nJ: (x0,x1,x2,x3) => x0.open(x1,x2,x3),
      nK: x0 => x0.value,
      nL: (x0,x1) => ({kind: x0,table: x1}),
      nM: (x0,x1,x2,x3,x4,x5,x6) => x0.dart_sqlite3_create_function_v2(x1,x2,x3,x4,x5,x6),
      nN: x0 => x0.createSyncAccessHandle(),
      nO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3,x4) { return wasmFunction(f,arguments.length,x0,x1,x2,x3,x4) }),
      nP: (x0,x1) => x0.canShare(x1),
      nQ: (x0,x1,x2) => globalThis.firebase_database.onChildAdded(x0,x1,x2),
      nR: x0 => globalThis.firebase_auth.getAdditionalUserInfo(x0),
      nS: x0 => x0.tenantId,
      nT: (x0,x1,x2,x3,x4) => new firebase_firestore.FieldPath(x0,x1,x2,x3,x4),
      nU: x0 => globalThis.firebase_firestore.writeBatch(x0),
      nV: (x0,x1) => { x0.crossOrigin = x1 },
      o: o => [o],
      oB: Function.prototype.call.bind(DataView.prototype.getFloat32),
      oC: x0 => x0.navigator,
      oD: (x0,x1,x2) => x0.removeEventListener(x1,x2),
      oE: x0 => x0.offsetLeft,
      oF: x0 => ({runApp: x0}),
      oG: (ms, c) =>
      setInterval(() => dartInstance.exports.$invokeCallback(c), ms),
      oH: (x0,x1) => x0.dispatchEvent(x1),
      oI: (x0,x1,x2,x3,x4,x5) => x0.createImageBitmap(x1,x2,x3,x4,x5),
      oJ: x0 => x0.send(),
      oK: x0 => x0.done,
      oL: () => {
        return typeof process != "undefined" &&
               Object.prototype.toString.call(process) == "[object process]" &&
               process.platform == "win32"
      },
      oM: (x0,x1,x2,x3) => x0.sqlite3_result_error(x1,x2,x3),
      oN: x0 => ({create: x0}),
      oO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      oP: (x0,x1) => x0.share(x1),
      oQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      oR: x0 => globalThis.firebase_auth.OAuthProvider.credentialFromError(x0),
      oS: x0 => x0.currentUser,
      oT: (x0,x1,x2,x3,x4,x5) => new firebase_firestore.FieldPath(x0,x1,x2,x3,x4,x5),
      oU: x0 => x0.recaptchaSiteKey,
      oV: (x0,x1) => { x0.preload = x1 },
      p: (o0, o1) => [o0, o1],
      pB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Float32Array) return 1;
        return 2;
      },
      pC: Function.prototype.call.bind(String.prototype.toLowerCase),
      pD: x0 => x0.disconnect(),
      pE: x0 => x0.offsetParent,
      pF: Function.prototype.call.bind(DataView.prototype.setBigInt64),
      pG: () => Date.now(),
      pH: (x0,x1) => x0.createEvent(x1),
      pI: (x0,x1) => x0.createImageBitmap(x1),
      pJ: x0 => x0.type,
      pK: x0 => x0.cancel(),
      pL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      pM: (x0,x1,x2) => x0.sqlite3_result_subtype(x1,x2),
      pN: (x0,x1,x2) => x0.getFileHandle(x1,x2),
      pO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      pP: x0 => x0.message,
      pQ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      pR: x0 => x0.session,
      pS: x0 => x0.signOut(),
      pT: (x0,x1,x2,x3,x4,x5,x6) => new firebase_firestore.FieldPath(x0,x1,x2,x3,x4,x5,x6),
      pU: x0 => x0.measurementId,
      pV: x0 => x0.href,
      q: (o0, o1, o2) => [o0, o1, o2],
      qB: Function.prototype.call.bind(DataView.prototype.getUint32),
      qC: Object.is,
      qD: x0 => new Intl.Locale(x0),
      qE: x0 => x0.offsetY,
      qF: (o, start, length) => new BigInt64Array(o.buffer, o.byteOffset + start, length),
      qG: (x0,x1,x2,x3) => x0.pushState(x1,x2,x3),
      qH: (x0,x1,x2,x3) => x0.initEvent(x1,x2,x3),
      qI: x0 => new Blob(x0),
      qJ: x0 => x0.response,
      qK: x0 => x0.body,
      qL: (x0,x1) => x0.postMessage(x1),
      qM: (x0,x1,x2,x3,x4) => x0.sqlite3_result_blob64(x1,x2,x3,x4),
      qN: x0 => ({create: x0}),
      qO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      qP: (x0,x1,x2,x3) => x0.open(x1,x2,x3),
      qQ: (x0,x1,x2) => globalThis.firebase_database.onValue(x0,x1,x2),
      qR: x0 => x0.phoneNumber,
      qS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      qT: (x0,x1,x2,x3,x4,x5,x6,x7) => new firebase_firestore.FieldPath(x0,x1,x2,x3,x4,x5,x6,x7),
      qU: x0 => x0.appId,
      qV: x0 => x0.extraAssets,
      r: (o0, o1, o2, o3) => [o0, o1, o2, o3],
      rB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Uint32Array) return 1;
        return 2;
      },
      rC: x0 => x0.vendor,
      rD: x0 => x0.region,
      rE: x0 => x0.offsetX,
      rF: Function.prototype.call.bind(DataView.prototype.getBigInt64),
      rG: x0 => x0.history,
      rH: x0 => x0.readText(),
      rI: x0 => x0.close(),
      rJ: (x0,x1) => { x0.responseType = x1 },
      rK: x0 => x0.headers,
      rL: x0 => x0.close(),
      rM: (x0,x1,x2,x3,x4) => x0.sqlite3_result_text(x1,x2,x3,x4),
      rN: (x0,x1,x2) => x0.getDirectoryHandle(x1,x2),
      rO: (x0,x1) => x0.getBigInt64(x1),
      rP: x0 => x0.remove(),
      rQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      rR: x0 => x0.uid,
      rS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      rT: (x0,x1,x2,x3,x4,x5,x6,x7,x8) => new firebase_firestore.FieldPath(x0,x1,x2,x3,x4,x5,x6,x7,x8),
      rU: x0 => x0.messagingSenderId,
      rV: x0 => x0.fontManifest,
      s: (x0,x1,x2) => { x0[x1] = x2 },
      sB: Function.prototype.call.bind(DataView.prototype.getInt32),
      sC: (x0,x1) => x0.createTextNode(x1),
      sD: x0 => x0.script,
      sE: (o, p, r) => o.replace(p, () => r),
      sF: o => o.byteLength,
      sG: x0 => x0.search,
      sH: x0 => x0.clipboard,
      sI: x0 => x0.naturalHeight,
      sJ: x0 => x0.vendor,
      sK: x0 => x0.signal,
      sL: (x0,x1) => ({i: x0,p: x1}),
      sM: (x0,x1,x2) => x0.sqlite3_result_double(x1,x2),
      sN: (x0,x1) => new URL(x0,x1),
      sO: (x0,x1) => x0.getInt32(x1),
      sP: (x0,x1) => { x0.display = x1 },
      sQ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      sR: x0 => x0.enrollmentTime,
      sS: (x0,x1) => globalThis.firebase_auth.connectAuthEmulator(x0,x1),
      sT: (x0,x1,x2,x3,x4,x5,x6,x7,x8,x9) => new firebase_firestore.FieldPath(x0,x1,x2,x3,x4,x5,x6,x7,x8,x9),
      sU: x0 => x0.storageBucket,
      sV: x0 => x0.assetManifest,
      t: (o, p) => o[p],
      tB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Int32Array) return 1;
        return 2;
      },
      tC: (x0,x1) => { x0.id = x1 },
      tD: x0 => x0.language,
      tE: (o, p, r) => o.replaceAll(p, () => r),
      tF: () => typeof dartUseDateNowForTicks !== "undefined",
      tG: x0 => x0.location,
      tH: (x0,x1) => x0.writeText(x1),
      tI: x0 => x0.naturalWidth,
      tJ: x0 => x0.navigator,
      tK: (x0,x1,x2) => x0.open(x1,x2),
      tL: () => new Array(),
      tM: (x0,x1,x2) => x0.sqlite3_result_int64(x1,x2),
      tN: x0 => x0.pathname,
      tO: (x0,x1) => x0.read(x1),
      tP: x0 => x0.style,
      tQ: (x0,x1,x2) => globalThis.firebase_database.onChildRemoved(x0,x1,x2),
      tR: x0 => x0.factorId,
      tS: x0 => x0.name,
      tT: () => globalThis.firebase_firestore.documentId(),
      tU: x0 => x0.databaseURL,
      tV: x0 => x0.buildConfig,
      u: () => globalThis,
      uB: o => o instanceof Uint16Array,
      uC: (x0,x1) => { x0.nonce = x1 },
      uD: x0 => x0.languages,
      uE: x0 => x0.deltaMode,
      uF: () => Date.now(),
      uG: x0 => x0.pathname,
      uH: x0 => x0.unlock(),
      uI: (x0,x1) => { x0.src = x1 },
      uJ: () => globalThis.window,
      uK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      uL: (x0,x1) => ({c: x0,r: x1}),
      uM: (x0,x1) => x0.sqlite3_result_null(x1),
      uN: x0 => x0.getDirectory(),
      uO: (x0,x1,x2) => x0.read(x1,x2),
      uP: (x0,x1) => ({files: x0,text: x1}),
      uQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      uR: x0 => x0.displayName,
      uS: x0 => x0.sessionStorage,
      uT: (x0,x1) => new firebase_firestore.Timestamp(x0,x1),
      uU: x0 => x0.authDomain,
      uV: x0 => x0.length,
      v: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      vB: Function.prototype.call.bind(DataView.prototype.getUint16),
      vC: x0 => x0.nonce,
      vD: (x0,x1) => x0.observe(x1),
      vE: x0 => x0.deltaY,
      vF: () => 1000 * performance.now(),
      vG: (x0,x1,x2,x3) => x0.replaceState(x1,x2,x3),
      vH: (x0,x1) => x0.lock(x1),
      vI: x0 => x0.displayHeight,
      vJ: (x0,x1) => x0.getRandomValues(x1),
      vK: (x0,x1) => x0.contains(x1),
      vL: (x0,x1) => { x0.onmessage = x1 },
      vM: (x0,x1) => x0.sqlite3_value_blob(x1),
      vN: x0 => x0.storage,
      vO: () => globalThis.WebAssembly,
      vP: x0 => ({files: x0}),
      vQ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      vR: x0 => x0.hints,
      vS: x0 => x0.hostname,
      vT: (x0,x1) => new firebase_firestore.GeoPoint(x0,x1),
      vU: x0 => x0.projectId,
      vV: x0 => x0.getReader(),
      w: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      wB: o => o instanceof Int16Array,
      wC: () => globalThis.window.flutterConfiguration,
      wD: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      wE: x0 => x0.deltaX,
      wF: (x0,x1) => x0.requestAnimationFrame(x1),
      wG: o => {
        const proto = Object.getPrototypeOf(o);
        return proto === Object.prototype || proto === null;
      },
      wH: x0 => x0.orientation,
      wI: x0 => x0.displayWidth,
      wJ: () => globalThis.crypto,
      wK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      wL: (o, a) => o == a,
      wM: (x0,x1) => x0.sqlite3_value_bytes(x1),
      wN: () => globalThis.navigator,
      wO: x0 => x0.href,
      wP: x0 => ({text: x0}),
      wQ: (x0,x1,x2) => globalThis.firebase_database.onChildChanged(x0,x1,x2),
      wR: x0 => x0.tenantId,
      wS: x0 => x0.location,
      wT: x0 => globalThis.firebase_firestore.vector(x0),
      wU: x0 => x0.apiKey,
      wV: x0 => x0.value,
      x: (x0,x1) => ({addView: x0,removeView: x1}),
      xB: Function.prototype.call.bind(DataView.prototype.getInt16),
      xC: (x0,x1) => x0.attachShadow(x1),
      xD: x0 => new ResizeObserver(x0),
      xE: x0 => x0.wheelDeltaY,
      xF: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      xG: o => Object.keys(o),
      xH: (x0,x1) => x0.querySelector(x1),
      xI: x0 => x0.duration,
      xJ: l => new DataView(new ArrayBuffer(l)),
      xK: (x0,x1) => x0.getAll(x1),
      xL: x0 => x0.r,
      xM: (x0,x1) => x0.sqlite3_value_text(x1),
      xN: (x0,x1) => globalThis.fetch(x0,x1),
      xO: (x0,x1) => x0.openCursor(x1),
      xP: () => ({}),
      xQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      xR: x0 => x0.phoneNumber,
      xS: x0 => x0.token,
      xT: x0 => globalThis.firebase_firestore.Bytes.fromUint8Array(x0),
      xU: x0 => x0.options,
      xV: x0 => x0.done,
      y: (l, r) => l === r,
      yB: o => o instanceof Uint8ClampedArray,
      yC: (x0,x1) => x0.createElement(x1),
      yD: (x0,x1) => x0.getPropertyValue(x1),
      yE: x0 => x0.wheelDeltaX,
      yF: x0 => x0.now(),
      yG: x0 => x0.state,
      yH: (x0,x1) => { x0.title = x1 },
      yI: (x0,x1) => ({frameIndex: x0,completeFramesOnly: x1}),
      yJ: x0 => globalThis.URL.createObjectURL(x0),
      yK: x0 => x0.value,
      yL: x0 => x0.c,
      yM: (x0,x1) => x0.sqlite3_value_double(x1),
      yN: (x0,x1) => x0.sqlite3session_delete(x1),
      yO: x0 => x0.arrayBuffer(),
      yP: (x0,x1,x2) => new File(x0,x1,x2),
      yQ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      yR: x0 => x0.email,
      yS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      yT: (x0,x1) => globalThis.firebase_firestore.getFirestore(x0,x1),
      yU: () => globalThis.firebase_core.getApps(),
      yV: x0 => x0.read(),
      z: x0 => x0.random(),
      zB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Uint8Array) return 1;
        return 2;
      },
      zC: x0 => x0.scale,
      zD: x0 => globalThis.parseFloat(x0),
      zE: x0 => x0.bottom,
      zF: x0 => x0.performance,
      zG: x0 => x0.hash,
      zH: (x0,x1) => x0.vibrate(x1),
      zI: (x0,x1) => x0.decode(x1),
      zJ: x0 => ({type: x0}),
      zK: x0 => x0.openCursor(),
      zL: x0 => x0.p,
      zM: (x0,x1) => x0.sqlite3_value_int64(x1),
      zN: (x0,x1,x2,x3) => x0.register(x1,x2,x3),
      zO: () => globalThis.Blob,
      zP: (x0,x1) => { x0.type = x1 },
      zQ: (x0,x1,x2) => globalThis.firebase_database.onChildMoved(x0,x1,x2),
      zR: (x0,x1) => globalThis.firebase_auth.getMultiFactorResolver(x0,x1),
      zS: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      zT: () => globalThis.firebase_firestore.count(),
      zU: (x0,x1,x2,x3,x4,x5,x6,x7,x8) => ({apiKey: x0,authDomain: x1,databaseURL: x2,projectId: x3,storageBucket: x4,messagingSenderId: x5,measurementId: x6,appId: x7,recaptchaSiteKey: x8}),
      zV: x0 => x0.body,

    };

    const baseImports = {
      _: dart2wasm,
      Math: Math,
      Date: Date,
      Object: Object,
      Array: Array,
      Reflect: Reflect,
      WebAssembly: {
        JSTag: WebAssembly.JSTag,
      },
      "": new Proxy({}, { get(_, prop) { return prop; } }),

    };

    

    dartInstance = await WebAssembly.instantiate(this.module, {
      ...baseImports,
      ...additionalImports,
      
    });

    return new InstantiatedApp(this, dartInstance);
  }
}

class InstantiatedApp {
  constructor(compiledApp, instantiatedModule) {
    this.compiledApp = compiledApp;
    this.instantiatedModule = instantiatedModule;
  }

  // Call the main function with the given arguments.
  invokeMain(...args) {
    this.instantiatedModule.exports.$invokeMain(args);
  }
}
