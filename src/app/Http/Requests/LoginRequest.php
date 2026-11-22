<?php

declare(strict_types=1);

namespace App\Http\Requests;

final class LoginRequest extends PublicFormRequest
{
    public function rules(): array
    {
        return [
            'email'    => ['required', 'string', 'email'],
            'password' => ['required', 'string'],
        ];
    }
}
