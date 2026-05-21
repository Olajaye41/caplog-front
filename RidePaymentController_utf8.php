<?php

namespace App\Http\Controllers;

use App\Models\PaymentMethod;
use App\Models\Ride;
use App\Services\PaystackService;
use App\Services\RidePaymentService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use RuntimeException;

class RidePaymentController extends Controller
{
    public function __construct(
        private RidePaymentService $payments,
        private PaystackService $paystack,
    ) {
    }

    public function checkout(Request $request, Ride $ride)
    {
        $user = $request->user();
        if (!$user || $ride->passenger_id !== $user->id) {
            return response()->json([
                'message' => 'You are not allowed to pay for this ride.',
                'status' => 'forbidden',
            ], 403);
        }

        $data = $request->validate([
            'payment_method_id' => ['nullable', 'string'],
        ]);

        $methodId = $data['payment_method_id'] ?? null;
        if ($methodId === 'cash' || $methodId === 'cash_atm' || $methodId === 'cash_transfer') {
            $ride->payment_status = 'awaiting_driver_confirmation';
            $ride->payment_reference = null;
            $ride->payment_method_id = $methodId === 'cash' ? null : $methodId;
            $ride->payment_channel = 'cash';
            $ride->payment_failed_reason = null;
            if ($ride->status !== 'awaiting_confirmation') {
                $ride->status = 'awaiting_confirmation';
            }
            $ride->save();
            return response()->json([
                'payment_status' => $ride->payment_status,
                'channel' => $ride->payment_channel,
            ]);
        }

        if ($methodId === 'paystack-open-channel') {
            return $this->startOpenChannelCheckout($ride, [
                'card',
                'bank',
                'ussd',
                'bank_transfer',
            ]);
        }

        if ($methodId) {
            $method = PaymentMethod::where('user_id', $user->id)
                ->where('id', $methodId)
                ->first();
            if (!$method) {
                return response()->json([
                    'message' => 'Payment method not found.',
                ], 404);
            }

            $result = $this->payments->charge($ride, $method);
            return response()->json($this->buildCheckoutResponse($ride, $result));
        }

        if ($ride->payment_channel === 'paystack_open') {
            return $this->startOpenChannelCheckout($ride, [
                'card',
                'bank',
                'ussd',
                'bank_transfer',
            ]);
        }

        return response()->json([
            'message' => 'Payment method is required.',
        ], 422);
    }

    public function confirm(Request $request, Ride $ride)
    {
        $user = $request->user();
        if (!$user || $ride->passenger_id !== $user->id) {
            return response()->json([
                'message' => 'You are not allowed to confirm this payment.',
                'status' => 'forbidden',
            ], 403);
        }

        $data = $request->validate([
            'reference' => ['required', 'string'],
        ]);

        try {
            $payload = $this->paystack->verifyTransaction($data['reference']);
        } catch (RuntimeException $exception) {
            return response()->json([
                'payment_status' => 'failed',
                'message' => $exception->getMessage(),
            ], 422);
        }

        $status = $payload['status'] ?? null;
        if ($status !== 'success') {
            $message = $payload['gateway_response'] ?? 'Payment failed';
            $ride->payment_status = 'failed';
            $ride->payment_failed_reason = $message;
            $ride->save();
            return response()->json([
                'payment_status' => 'failed',
                'message' => $message,
            ], 422);
        }

        $channel = $payload['channel'] ?? 'paystack';
        $this->payments->recordExternalSuccess($ride, $data['reference'], $channel);

        return response()->json([
            'payment_status' => $ride->payment_status,
            'channel' => $channel,
        ]);
    }

    private function startOpenChannelCheckout(Ride $ride, array $channels)
    {
        if (!$ride->total || $ride->total <= 0) {
            return response()->json([
                'message' => 'Ride total is missing.',
            ], 422);
        }

        $amountKobo = (int) round($ride->total * 100);
        $email = $ride->passenger?->email
            ?? ($ride->passenger?->name ? $ride->passenger->name . '@example.test' : null)
            ?? 'user@example.test';

        try {
            $checkout = $this->paystack->initializeTransaction($email, $amountKobo, [
                'channels' => $channels,
                'metadata' => [
                    'ride_id' => $ride->id,
                ],
                'callback_url' => config('paystack.callback_url') ?: (config('app.url') . '/paystack/callback'),
            ]);
        } catch (\Throwable $exception) {
            Log::error('Paystack open checkout failed', [
                'ride_id' => $ride->id,
                'error' => $exception->getMessage(),
            ]);
            return response()->json([
                'message' => 'Unable to create Paystack checkout.',
            ], 422);
        }

        $ride->payment_status = 'action_required';
        $ride->payment_reference = $checkout['reference'] ?? null;
        $ride->payment_method_id = null;
        $ride->payment_channel = 'paystack_open';
        $ride->payment_failed_reason = null;
        $ride->save();

        return response()->json([
            'requires_action' => true,
            'authorization_url' => $checkout['authorization_url'] ?? null,
            'reference' => $ride->payment_reference,
            'payment_status' => $ride->payment_status,
        ]);
    }

    private function buildCheckoutResponse(Ride $ride, array $result): array
    {
        $payload = [
            'payment_status' => $ride->payment_status,
            'reference' => $result['reference'] ?? null,
            'message' => $result['message'] ?? null,
            'channel' => $result['channel'] ?? null,
        ];

        if (!empty($result['requires_action'])) {
            $payload['requires_action'] = true;
            $payload['authorization_url'] = $result['authorization_url'] ?? null;
        }

        return $payload;
    }
}
