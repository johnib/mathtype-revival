// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// The Worker entry: only the handler (workerd allows no other exports here). The code is in relay.js.
import { handle } from "./relay.js";

export default {
  fetch: (request, env) => handle(request, env),
};
