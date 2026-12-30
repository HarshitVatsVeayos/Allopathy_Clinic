// File: amplify/data/clinicalOpsResolver.js
// Purpose: AppSync JS resolver forwarding authorized custom operations to the shared ClinicalOpsLambdaDs Lambda.

import { util } from '@aws-appsync/utils';

/**
 * Forwards GraphQL field metadata, arguments, and Cognito identity to clinicalOpsHandler.
 */
export function request(ctx) {
  return {
    operation: 'Invoke',
    payload: {
      typeName: ctx.info.parentTypeName,
      fieldName: ctx.info.fieldName,
      arguments: ctx.arguments,
      identity: ctx.identity,
      source: ctx.source,
    },
  };
}

/**
 * Propagates Lambda errors and returns valid JSON strings for AWSJSON return fields.
 */
export function response(ctx) {
  if (ctx.error) {
    util.error(ctx.error.message, ctx.error.type);
  }
  return ctx.result ?? null;
}
